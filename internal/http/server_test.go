package http

import (
	"bytes"
	"compress/gzip"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	cryptorand "crypto/rand"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"image"
	"image/png"
	"io"
	"math/rand/v2"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"testing/fstest"
	"time"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/db"
	"github.com/jamiebrynes7/celadon/internal/game"
	"github.com/jamiebrynes7/celadon/internal/images"
	"github.com/jamiebrynes7/celadon/internal/metrics"
	"github.com/jamiebrynes7/celadon/internal/notify"
)

const script = "console.log('a ticket a day')"

// firstDay is when the game under test starts, and so has one ticket.
var firstDay = time.Date(2026, 12, 29, 18, 0, 0, 0, time.UTC)

type testServer struct {
	http.Handler
	game  *game.Game
	store *images.Store
	db    *db.DB
	push  *pushService
	now   time.Time
}

func handler(t *testing.T) *testServer {
	t.Helper()
	return handlerWith(t, nil)
}

// handlerWith makes a server that sends notifications to browsers if there is an address.
func handlerWith(t *testing.T, address *url.URL) *testServer {
	t.Helper()
	return newTestServer(t, address, nil, true)
}

// handlerForApp makes a server that sends notifications to the iPhone app alone.
func handlerForApp(t *testing.T) *testServer {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), cryptorand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	return newTestServer(t, nil, &notify.Apple{Key: key, KeyID: "ABC123DEFG", TeamID: "DEF123GHIJ", AppID: "com.example.celadon"}, true)
}

func newTestServer(t *testing.T, address *url.URL, apple *notify.Apple, hasTodoist bool) *testServer {
	t.Helper()
	sets, err := catalogue.Sets()
	if err != nil {
		t.Fatal(err)
	}
	store, err := images.Open(t.TempDir(), catalogue.Originals(sets))
	if err != nil {
		t.Fatal(err)
	}
	web, err := LoadWeb(fstest.MapFS{
		"index.html":           {Data: []byte("<!doctype html>")},
		"assets/index-1234.js": {Data: []byte(script)},
		"favicon.svg":          {Data: []byte("<svg/>")},
		"favicon.ico":          {Data: []byte("ico")},
		"favicon-96.png":       {Data: []byte("png")},
		"manifest.webmanifest": {Data: []byte("{}")},
	})
	if err != nil {
		t.Fatal(err)
	}
	database, err := db.Connect(t.Context(), filepath.Join(t.TempDir(), "celadon.db"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = database.Close() })

	s := &testServer{store: store, push: &pushService{}, now: firstDay}
	m := metrics.New(store.Counts)
	packs := game.New(game.Config{
		DB: database, Sets: sets, Rand: rand.NewPCG(1, 1), Now: func() time.Time { return s.now }, Location: time.UTC, CoinsPerTask: 12, PackPrice: 60, HasTodoist: hasTodoist, Metrics: m,
	})
	s.game = packs
	s.at(t, firstDay)
	if err := packs.UnlockSets(t.Context()); err != nil {
		t.Fatal(err)
	}
	var notifier *notify.Notifier
	if address != nil || apple != nil {
		if notifier, err = notify.New(t.Context(), notify.Config{DB: database, Address: address, Apple: apple, Client: &http.Client{Transport: s.push}, Metrics: m}); err != nil {
			t.Fatal(err)
		}
	}
	s.db = database
	s.Handler = newMux(Deps{Game: packs, Sets: sets, Images: store, Web: web, Metrics: m, Notifier: notifier, Now: func() time.Time { return s.now }})
	return s
}

// at sets the clock and runs the daily job.
func (s *testServer) at(t *testing.T, now time.Time) {
	t.Helper()
	s.now = now
	if err := s.game.GrantDaily(t.Context()); err != nil {
		t.Fatal(err)
	}
}

func do(h http.Handler, method, path string, header http.Header) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, path, nil)
	req.Header = header
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec
}

// call sends a JSON request and reads the answer into a T, unless the answer has no content.
func call[T any](t *testing.T, h http.Handler, method, path, body string, wantStatus int) T {
	t.Helper()
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(method, path, strings.NewReader(body)))
	if rec.Code != wantStatus {
		t.Fatalf("%s %s: status %d, want %d, body %s", method, path, rec.Code, wantStatus, rec.Body)
	}
	var answer T
	if wantStatus != http.StatusNoContent {
		if err := json.Unmarshal(rec.Body.Bytes(), &answer); err != nil {
			t.Fatalf("%s %s: %v in %s", method, path, err, rec.Body)
		}
	}
	return answer
}

func openingPath(id int64) string { return fmt.Sprintf("/api/packs/%d/opening", id) }

func open(t *testing.T, h http.Handler, id int64) openingResponse {
	t.Helper()
	return call[openingResponse](t, h, http.MethodPut, openingPath(id), "", http.StatusOK)
}

func getHome(t *testing.T, h http.Handler) homeResponse {
	t.Helper()
	return call[homeResponse](t, h, http.MethodGet, "/api/home", "", http.StatusOK)
}

const withTicket, withCoins = `{"set":"base1","payment":"ticket"}`, `{"set":"base1","payment":"coins"}`

func purchasePath(number int64) string { return fmt.Sprintf("/api/purchases/%d", number) }

// take takes the pack in front for a ticket.
func take(t *testing.T, h http.Handler) packResponse {
	t.Helper()
	return call[packResponse](t, h, http.MethodPut, purchasePath(getHome(t, h).Store.NextPurchase), withTicket, http.StatusOK)
}

// openNext takes a pack for a ticket and opens it.
func openNext(t *testing.T, h http.Handler) openingResponse {
	t.Helper()
	return open(t, h, take(t, h).ID)
}

func TestOpenPacks(t *testing.T) {
	h := handler(t)
	h.at(t, firstDay.AddDate(0, 0, 29))
	sawHolo := false
	had := map[string]bool{}
	earned := 0
	for range 30 {
		p := openNext(t, h)
		if len(p.Cards) != 11 || p.Set.ID != "base1" || p.Wrapper.ID == "" || p.Wrapper.Name == "" || p.Foil == "" || p.Seen != 0 || p.Finished {
			t.Fatalf("incomplete pack %+v", p)
		}
		if p.CardBack != "" || p.Wrapper.Front != "" || p.Cards[0].Image != "" {
			t.Fatal("the pack links to images that aren't there")
		}
		for _, c := range p.Cards {
			if c.IsNew == had[c.ID] || (c.Coins > 0) == c.IsNew {
				t.Errorf("%s is new: %v, and gives %d coins, had it: %v", c.ID, c.IsNew, c.Coins, had[c.ID])
			}
			had[c.ID] = true
			earned += c.Coins
			if (c.Mask != "") != (c.Rarity == catalogue.RareHolo) {
				t.Errorf("%s (%s) has mask %q", c.ID, c.Rarity, c.Mask)
			}
			if c.Mask == "" {
				continue
			}
			sawHolo = true
			mask := do(h, http.MethodGet, c.Mask, nil)
			if mask.Code != http.StatusOK || !images.IsWebP(mask.Body.Bytes()) {
				t.Errorf("mask %s: status %d", c.Mask, mask.Code)
			}
		}
		call[any](t, h, http.MethodPut, openingPath(p.ID)+"/finished", "", http.StatusNoContent)
	}
	if !sawHolo {
		t.Error("no holo in 30 packs")
	}
	if home := getHome(t, h); earned == 0 || home.Coins != earned {
		t.Errorf("home has %d coins, but the cards gave %d", home.Coins, earned)
	}
	if rec := do(h, http.MethodGet, "/metrics", nil); !strings.Contains(rec.Body.String(), "celadon_packs_drawn_total 30\n") ||
		!strings.Contains(rec.Body.String(), "celadon_images_missing 482\n") {
		t.Errorf("metrics are\n%s", rec.Body)
	}
}

func TestHome(t *testing.T) {
	h := handler(t)
	home := getHome(t, h)
	if home.Tickets != 1 || home.Waiting == nil || len(home.Waiting) != 0 || home.HalfOpen == nil || len(home.HalfOpen) != 0 {
		t.Errorf("a new game is %+v", home)
	}
	if s := home.Store; s.NextPurchase != 1 || s.CoinPrice != 60 || len(s.Lanes) != 1 || s.Lanes[0].Set != (setResponse{"base1", "Base Set"}) || s.Lanes[0].Wrapper.Name == "" {
		t.Errorf("the store is %+v", s)
	}
	if want := []progressResponse{{Set: setResponse{"base1", "Base Set"}, Needed: 64}, {Set: setResponse{"base2", "Jungle"}, Needed: 32}, {Set: setResponse{"base3", "Fossil"}, Needed: 32}}; !reflect.DeepEqual(home.Sets, want) {
		t.Errorf("the sets are %+v, want %+v", home.Sets, want)
	}
	if home.Now != firstDay.UnixMilli() || home.NextTicketAt-home.Now != (11*time.Hour).Milliseconds() {
		t.Errorf("it is %d and the next ticket comes at %d", home.Now, home.NextTicketAt)
	}

	taken := take(t, h)
	id := taken.ID
	if lane := home.Store.Lanes[0]; taken.Set != lane.Set || taken.Wrapper != lane.Wrapper {
		t.Errorf("took %+v, but %+v was in front", taken, lane)
	}
	if home = getHome(t, h); home.Tickets != 0 || !reflect.DeepEqual(home.Waiting, []packResponse{taken}) {
		t.Errorf("home is %+v, want no tickets and %+v", home, taken)
	}
	opened := open(t, h, id)
	if opened.Set != taken.Set || opened.Wrapper != taken.Wrapper {
		t.Errorf("opened %+v, but took %+v", opened, taken)
	}
	path := openingPath(id)
	call[any](t, h, http.MethodPut, path+"/seen", `{"seen":4}`, http.StatusNoContent)
	call[any](t, h, http.MethodPut, path+"/seen", `{"seen":2}`, http.StatusNoContent)

	home = getHome(t, h)
	want := []halfOpenResponse{{ID: id, Set: opened.Set, Wrapper: opened.Wrapper, Cards: 11, Seen: 4}}
	if len(home.Waiting) != 0 || home.Waiting == nil || !reflect.DeepEqual(home.HalfOpen, want) {
		t.Errorf("home is %+v, want no packs and %+v", home, want)
	}

	opened.Seen = 4
	if again := call[openingResponse](t, h, http.MethodGet, path, "", http.StatusOK); !reflect.DeepEqual(again, opened) {
		t.Errorf("the half-open pack is\n%+v, want\n%+v", again, opened)
	}
	if again := open(t, h, id); !reflect.DeepEqual(again, opened) {
		t.Errorf("opening it again gives\n%+v, want\n%+v", again, opened)
	}

	call[any](t, h, http.MethodPut, path+"/finished", "", http.StatusNoContent)
	call[any](t, h, http.MethodPut, path+"/finished", "", http.StatusNoContent)
	if home = getHome(t, h); len(home.HalfOpen) != 0 {
		t.Errorf("a finished pack is still on home: %+v", home.HalfOpen)
	}
}

func TestRefusals(t *testing.T) {
	h := handler(t)
	opened := openingPath(openNext(t, h).ID)
	const none = "/api/packs/99/opening"

	for _, c := range []struct {
		method, path, body string
		status             int
	}{
		{http.MethodPut, none, "", http.StatusNotFound},
		{http.MethodPut, "/api/packs/oldest/opening", "", http.StatusBadRequest},
		{http.MethodGet, none, "", http.StatusNotFound},
		{http.MethodPut, none + "/seen", `{"seen":1}`, http.StatusNotFound},
		{http.MethodPut, none + "/finished", "", http.StatusNotFound},
		{http.MethodPut, opened + "/seen", `{"seen":12}`, http.StatusBadRequest},
		{http.MethodPut, opened + "/seen", `{"seen":"all"}`, http.StatusBadRequest},
	} {
		if answer := call[errorResponse](t, h, c.method, c.path, c.body, c.status); answer.Error == "" {
			t.Errorf("%s %s %s doesn't say what is wrong", c.method, c.path, c.body)
		}
	}
	if rec := do(h, http.MethodPost, "/api/packs", nil); rec.Code == http.StatusOK {
		t.Error("packs can still be had for free")
	}
}

func TestPurchases(t *testing.T) {
	h := handler(t)
	want := func(tickets, coins int, next int64, sync syncResponse, packs int) {
		t.Helper()
		got := getHome(t, h)
		if got.Tickets != tickets || got.Coins != coins || got.Store.NextPurchase != next || got.Sync == nil || *got.Sync != sync || len(got.Waiting) != packs {
			t.Errorf("home is %+v with %+v, want %d tickets, %d coins, purchase %d next, %+v and %d packs", got, got.Sync, tickets, coins, next, sync, packs)
		}
	}
	refused := func(number int64, body, code string) {
		t.Helper()
		if got := call[errorResponse](t, h, http.MethodPut, purchasePath(number), body, http.StatusConflict); got.Error != code {
			t.Errorf("the error is %q, want %q", got.Error, code)
		}
	}
	want(1, 0, 1, syncResponse{}, 0)
	refused(1, withCoins, "too_few_coins")

	var completions []game.Completion
	for i := range 6 {
		completions = append(completions, game.Completion{ID: strconv.Itoa(i + 1), At: firstDay})
	}
	if err := h.game.SaveCompletions(t.Context(), firstDay, completions); err != nil {
		t.Fatal(err)
	}
	synced := syncResponse{SyncedAt: firstDay.UnixMilli()}
	want(1, 72, 1, synced, 0)
	first := call[packResponse](t, h, http.MethodPut, purchasePath(1), withTicket, http.StatusOK)
	if again := call[packResponse](t, h, http.MethodPut, purchasePath(1), withTicket, http.StatusOK); again != first {
		t.Errorf("asked again, the purchase gave %+v, not %+v", again, first)
	}
	want(0, 72, 2, synced, 1)
	refused(2, withTicket, "no_ticket")
	call[packResponse](t, h, http.MethodPut, purchasePath(2), withCoins, http.StatusOK)
	want(0, 12, 3, synced, 2)
	if last := getHome(t, h).Store.Lanes[0].LastPurchase; last != 2 {
		t.Errorf("the lane's last purchase is %d, want 2", last)
	}

	for _, c := range []struct{ number, body string }{
		{"0", withTicket}, {"4", withTicket}, {"one", withTicket}, {"3", `{"set":"base99","payment":"ticket"}`}, {"3", `{"set":"base2","payment":"ticket"}`}, {"3", `{"set":"base1"}`}, {"3", ""},
	} {
		call[errorResponse](t, h, http.MethodPut, "/api/purchases/"+c.number, c.body, http.StatusBadRequest)
	}
}

type roundTrip func(*http.Request) (*http.Response, error)

func (f roundTrip) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

// fillImages downloads every image from a made-up internet that answers with original.
func fillImages(t *testing.T, store *images.Store, original []byte) {
	t.Helper()
	client := &http.Client{Transport: roundTrip(func(r *http.Request) (*http.Response, error) {
		return &http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(bytes.NewReader(original)), Request: r}, nil
	})}
	// Each image holds its own name.
	convert := func(_ context.Context, _, out string, v images.Version) error {
		data := append([]byte("RIFF\x00\x00\x00\x00WEBP"), v.Name...)
		binary.LittleEndian.PutUint32(data[4:], uint32(len(data)-8))
		return os.WriteFile(out, data, 0o644)
	}
	images.NewFetcher(store, client, convert, metrics.New(store.Counts)).Run(t.Context())
}

func TestPackLinksToItsImages(t *testing.T) {
	h := handler(t)
	store := h.store
	var original bytes.Buffer
	if err := png.Encode(&original, image.NewGray(image.Rect(0, 0, 600, 825))); err != nil {
		t.Fatal(err)
	}
	fillImages(t, store, original.Bytes())

	p := openNext(t, h)
	links := map[string]string{
		p.CardBack:      "card-back",
		p.Wrapper.Front: "base1-" + p.Wrapper.ID + "-front",
		p.Wrapper.Back:  "base1-" + p.Wrapper.ID + "-back",
	}
	for _, c := range p.Cards {
		links[c.Image], links[c.Small] = c.ID, c.ID+"-small"
	}
	if len(links) != 3+2*11 {
		t.Errorf("%d different links, want 25", len(links))
	}
	for link, want := range links {
		rec := do(h, http.MethodGet, link, nil)
		if body := rec.Body.Bytes(); rec.Code != http.StatusOK || !images.IsWebP(body) || string(body[12:]) != want {
			t.Errorf("%q: status %d, body %q, want the image %s", link, rec.Code, body, want)
		}
	}
}

func TestWebFiles(t *testing.T) {
	h := handler(t)

	rec := do(h, http.MethodGet, "/", nil)
	if rec.Code != http.StatusOK || rec.Header().Get("Cache-Control") != "no-cache" || !strings.HasPrefix(rec.Header().Get("Content-Type"), "text/html") {
		t.Errorf("index: status %d, headers %v", rec.Code, rec.Header())
	}

	rec = do(h, http.MethodGet, "/assets/index-1234.js", http.Header{"Accept-Encoding": {"gzip, br"}})
	if rec.Header().Get("Content-Encoding") != "gzip" || !strings.Contains(rec.Header().Get("Cache-Control"), "immutable") {
		t.Fatalf("script: headers %v", rec.Header())
	}
	z, err := gzip.NewReader(rec.Body)
	if err != nil {
		t.Fatal(err)
	}
	if body, err := io.ReadAll(z); err != nil || string(body) != script {
		t.Errorf("script unpacks to %q (%v)", body, err)
	}

	if rec := do(h, http.MethodGet, "/assets/index-1234.js", nil); rec.Body.String() != script {
		t.Errorf("without gzip the script is %q", rec.Body)
	}
	if rec := do(h, http.MethodGet, "/nothing", nil); rec.Code != http.StatusNotFound {
		t.Errorf("unknown path: status %d", rec.Code)
	}
}

func TestContentTypes(t *testing.T) {
	h := handler(t)
	for _, c := range []struct{ path, contentType, encoding string }{
		{"/favicon.svg", "image/svg+xml", "gzip"},
		{"/favicon.ico", "image/x-icon", ""},
		{"/favicon-96.png", "image/png", ""},
		{"/manifest.webmanifest", "application/manifest+json", "gzip"},
	} {
		rec := do(h, http.MethodGet, c.path, http.Header{"Accept-Encoding": {"gzip"}})
		got := rec.Header()
		if rec.Code != http.StatusOK || got.Get("Content-Type") != c.contentType || got.Get("Content-Encoding") != c.encoding || got.Get("Cache-Control") != "no-cache" {
			t.Errorf("%s: status %d, headers %v", c.path, rec.Code, got)
		}
	}
}

func TestLoadWebNeedsAnIndex(t *testing.T) {
	if _, err := LoadWeb(fstest.MapFS{}); err == nil {
		t.Error("an empty folder loads")
	}
}
