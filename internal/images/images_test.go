package images

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"image"
	"image/png"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"testing/synctest"
	"time"
)

// web answers requests without a network, which synctest can't wait for.
type web struct {
	mu     sync.Mutex
	bodies map[string][]byte
	asked  map[string][]time.Time
}

func (w *web) RoundTrip(r *http.Request) (*http.Response, error) {
	w.mu.Lock()
	defer w.mu.Unlock()
	url := r.URL.String()
	w.asked[url] = append(w.asked[url], time.Now())
	body, ok := w.bodies[url]
	status := http.StatusOK
	if !ok {
		status = http.StatusNotFound
	}
	return &http.Response{StatusCode: status, Body: io.NopCloser(bytes.NewReader(body)), Request: r}, nil
}

func (w *web) set(url string, body []byte) {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.bodies[url] = body
}

func (w *web) requests(url string) []time.Time {
	w.mu.Lock()
	defer w.mu.Unlock()
	return w.asked[url]
}

type failures struct {
	mu sync.Mutex
	n  int
}

func (f *failures) ImageFailed() {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.n++
}

func (f *failures) count() int {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.n
}

func fakeWebP(content string) []byte {
	data := append([]byte("RIFF\x00\x00\x00\x00WEBP"), content...)
	binary.LittleEndian.PutUint32(data[4:], uint32(len(data)-8))
	return data
}

func fakeConvert(_ context.Context, in, out string, v Version) error {
	original, err := os.ReadFile(in)
	if err != nil {
		return err
	}
	return os.WriteFile(out, fakeWebP(v.Name+shortHash(original)), 0o644)
}

func pngOf(t *testing.T, w, h int) []byte {
	t.Helper()
	var b bytes.Buffer
	if err := png.Encode(&b, image.NewRGBA(image.Rect(0, 0, w, h))); err != nil {
		t.Fatal(err)
	}
	return b.Bytes()
}

func card(n string) Original {
	return Original{URL: "https://cards.test/" + n + ".png", Versions: []Version{
		{Name: n, Width: 600, Height: 825, Quality: 82},
		{Name: n + "-small", Width: 300, Height: 413, Quality: 80},
	}}
}

func open(t *testing.T, dir string, originals ...Original) *Store {
	t.Helper()
	s, err := Open(dir, originals)
	if err != nil {
		t.Fatal(err)
	}
	return s
}

func TestRunFillsAnEmptyFolder(t *testing.T) {
	dir := filepath.Join(t.TempDir(), "new")
	w := &web{bodies: map[string][]byte{}, asked: map[string][]time.Time{}}
	var originals []Original
	for _, n := range []string{"a", "b", "c", "d", "e", "f"} {
		originals = append(originals, card(n))
		w.bodies[card(n).URL] = pngOf(t, 600, 825)
	}

	s := open(t, dir, originals...)
	if ready, missing := s.Counts(); ready != 0 || missing != 12 {
		t.Fatalf("empty folder has %d ready and %d missing", ready, missing)
	}
	NewFetcher(s, &http.Client{Transport: w}, fakeConvert, &failures{}).Run(t.Context())
	if ready, missing := s.Counts(); ready != 12 || missing != 0 {
		t.Fatalf("%d ready and %d missing after fetching", ready, missing)
	}

	again := open(t, dir, originals...)
	NewFetcher(again, &http.Client{Transport: w}, fakeConvert, &failures{}).Run(t.Context())
	if again.Served("a-small") == "" || again.Served("a-small") != s.Served("a-small") {
		t.Errorf("served as %q after a restart, %q before", again.Served("a-small"), s.Served("a-small"))
	}
	if n := len(w.requests(card("a").URL)); n != 1 {
		t.Errorf("downloaded %d times, want 1", n)
	}
}

func TestRunRetriesFailuresWithGrowingPauses(t *testing.T) {
	good := pngOf(t, 600, 825)
	bad := map[string][]byte{
		"missing":     nil,
		"error page":  []byte("<html>sorry</html>"),
		"placeholder": pngOf(t, 40, 40),
		"cut short":   good[:len(good)/2],
	}
	for name, body := range bad {
		t.Run(name, func(t *testing.T) {
			dir := t.TempDir()
			synctest.Test(t, func(t *testing.T) {
				w := &web{bodies: map[string][]byte{card("ok").URL: good}, asked: map[string][]time.Time{}}
				if body != nil {
					w.bodies[card("bad").URL] = body
				}
				s, fails := open(t, dir, card("bad"), card("ok")), &failures{}
				done := make(chan struct{})
				go func() {
					defer close(done)
					NewFetcher(s, &http.Client{Transport: w}, fakeConvert, fails).Run(t.Context())
				}()

				time.Sleep(4 * time.Minute)
				if s.Served("ok") == "" || s.Served("bad") != "" {
					t.Fatalf("ok is served as %q and bad as %q", s.Served("ok"), s.Served("bad"))
				}
				asked := w.requests(card("bad").URL)
				if len(asked) != 3 || asked[1].Sub(asked[0]) != time.Minute || asked[2].Sub(asked[1]) != 2*time.Minute {
					t.Fatalf("tried at %v, want pauses of 1 and 2 minutes", asked)
				}
				if n := fails.count(); n != 3 {
					t.Errorf("counted %d failures, want 3", n)
				}

				w.set(card("bad").URL, good)
				<-done
				if s.Served("bad") == "" {
					t.Error("still missing after the original came back")
				}
				if n := len(w.requests(card("ok").URL)); n != 1 {
					t.Errorf("the good image was downloaded %d times, want 1", n)
				}
			})
		})
	}
}

func TestRunStopsWithItsContext(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		ctx, cancel := context.WithCancel(t.Context())
		w := &web{bodies: map[string][]byte{}, asked: map[string][]time.Time{}}
		done := make(chan struct{})
		go func() {
			defer close(done)
			NewFetcher(open(t, t.TempDir(), card("a")), &http.Client{Transport: w}, fakeConvert, &failures{}).Run(ctx)
		}()
		synctest.Wait()
		cancel()
		<-done
	})
}

func TestSmallOriginalsAreAllowedOnlyIfTheySaySo(t *testing.T) {
	small := pngOf(t, 75, 52)
	if err := checkImage(small, 40); err != nil {
		t.Errorf("an icon is refused: %v", err)
	}
	if err := checkImage(small, defaultMinSide); err == nil {
		t.Error("a tiny picture of a card is accepted")
	}
}

func TestFailedConversionLeavesNoFile(t *testing.T) {
	dir := t.TempDir()
	w := &web{bodies: map[string][]byte{card("a").URL: pngOf(t, 600, 825)}, asked: map[string][]time.Time{}}
	s := open(t, dir, card("a"))
	convert := func(_ context.Context, _, out string, _ Version) error {
		_ = os.WriteFile(out, []byte("RIFF"), 0o644)
		return errors.New("disk full")
	}
	NewFetcher(s, &http.Client{Transport: w}, convert, &failures{}).fetchAll(t.Context(), s.missing())

	files, err := filepath.Glob(filepath.Join(dir, "*.webp"))
	if err != nil || len(files) != 0 {
		t.Errorf("found %v (%v), want nothing", files, err)
	}
}

func TestOpenIgnoresBrokenFiles(t *testing.T) {
	dir, o := t.TempDir(), card("a")
	whole := fakeWebP("a picture")
	for i, data := range [][]byte{whole, whole[:len(whole)-3]} {
		if err := os.WriteFile(filepath.Join(dir, o.Versions[i].fileName(o.URL)), data, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	s := open(t, dir, o)
	if s.Served("a") == "" || s.Served("a-small") != "" {
		t.Errorf("served as %q and %q, want only the first", s.Served("a"), s.Served("a-small"))
	}
}

func TestChangedVersionIsMadeAgain(t *testing.T) {
	o := card("a")
	v := o.Versions[0]
	before := v.fileName(o.URL)
	v.Quality = 90
	if v.fileName(o.URL) == before {
		t.Error("a new quality keeps the old file")
	}
}

func TestServeFile(t *testing.T) {
	dir, o := t.TempDir(), card("a")
	content := fakeWebP("a picture")
	if err := os.WriteFile(filepath.Join(dir, o.Versions[0].fileName(o.URL)), content, 0o644); err != nil {
		t.Fatal(err)
	}
	s := open(t, dir, o)

	rec := httptest.NewRecorder()
	s.ServeFile(rec, httptest.NewRequest(http.MethodGet, "/", nil), s.Served("a"))
	if rec.Code != http.StatusOK || !bytes.Equal(rec.Body.Bytes(), content) {
		t.Errorf("status %d with %d bytes", rec.Code, rec.Body.Len())
	}
	if cc := rec.Header().Get("Cache-Control"); !strings.Contains(cc, "immutable") {
		t.Errorf("cache control %q", cc)
	}

	rec = httptest.NewRecorder()
	s.ServeFile(rec, httptest.NewRequest(http.MethodGet, "/", nil), "a.000000000000.webp")
	if rec.Code != http.StatusNotFound || rec.Header().Get("Cache-Control") != "" {
		t.Errorf("unknown file: status %d, cache control %q", rec.Code, rec.Header().Get("Cache-Control"))
	}
}

func TestCwebp(t *testing.T) {
	if _, err := exec.LookPath("cwebp"); err != nil {
		t.Skip("cwebp isn't installed")
	}
	dir := t.TempDir()
	in, out := filepath.Join(dir, "in"), filepath.Join(dir, "out.webp")
	if err := os.WriteFile(in, pngOf(t, 660, 921), 0o644); err != nil {
		t.Fatal(err)
	}
	err := Cwebp(t.Context(), in, out, Version{Crop: &Crop{4, 4, 652, 913}, Width: 600, Height: 825, Quality: 82})
	if err != nil {
		t.Fatal(err)
	}
	if data, err := os.ReadFile(out); err != nil || !IsWebP(data) {
		t.Errorf("didn't write a WebP (%v)", err)
	}
	if err := Cwebp(t.Context(), in, out, Version{Quality: 82}); err != nil {
		t.Errorf("can't keep the original's size: %v", err)
	}
	if err := Cwebp(t.Context(), filepath.Join(dir, "nothing"), out, Version{Width: 1, Height: 1}); err == nil {
		t.Error("no error for a missing original")
	}
}
