package notify

import (
	"bytes"
	"context"
	"crypto/aes"
	"crypto/cipher"
	"crypto/ecdh"
	"crypto/hkdf"
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/url"
	"path/filepath"
	"reflect"
	"strings"
	"sync"
	"testing"
	"testing/synctest"
	"time"

	"github.com/jamiebrynes7/celadon/internal/db"
)

const home = "https://celadon.example.com"

// device is a browser with a subscription.
type device struct {
	Subscription
	key  *ecdh.PrivateKey
	auth []byte
}

func newDevice(t *testing.T, name string) device {
	t.Helper()
	key, err := ecdh.P256().GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	auth := make([]byte, 16)
	_, _ = rand.Read(auth)
	encode := base64.RawURLEncoding.EncodeToString
	return device{Subscription{"https://web.push.apple.com/" + name, encode(key.PublicKey().Bytes()), encode(auth)}, key, auth}
}

// decrypt does what the browser does, by RFC 8291 and RFC 8188.
func (d device) decrypt(t *testing.T, body []byte) string {
	t.Helper()
	salt, size, keyLength := body[:16], binary.BigEndian.Uint32(body[16:20]), int(body[20])
	if len(body) > int(size) || len(body) > 4096 {
		t.Fatalf("%d bytes are more than a record of %d, or than Apple takes", len(body), size)
	}
	serverKey, sealed := body[21:21+keyLength], body[21+keyLength:]
	public, err := ecdh.P256().NewPublicKey(serverKey)
	if err != nil {
		t.Fatal(err)
	}
	shared, err := d.key.ECDH(public)
	if err != nil {
		t.Fatal(err)
	}
	derive := func(secret, salt []byte, info string, length int) []byte {
		key, err := hkdf.Key(sha256.New, secret, salt, info, length)
		if err != nil {
			t.Fatal(err)
		}
		return key
	}
	secret := derive(shared, d.auth, "WebPush: info\x00"+string(d.key.PublicKey().Bytes())+string(serverKey), 32)
	block, err := aes.NewCipher(derive(secret, salt, "Content-Encoding: aes128gcm\x00", 16))
	if err != nil {
		t.Fatal(err)
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		t.Fatal(err)
	}
	plain, err := gcm.Open(nil, derive(secret, salt, "Content-Encoding: nonce\x00", 12), sealed, nil)
	if err != nil {
		t.Fatal(err)
	}
	return string(bytes.TrimSuffix(bytes.TrimRight(plain, "\x00"), []byte{2}))
}

type request struct {
	path   string
	header http.Header
	body   []byte
	at     time.Time
}

// pushService answers like Apple's, and refuses topics like it.
type pushService struct {
	mu       sync.Mutex // the two kinds of messages are sent side by side
	requests []request
	// answers has the statuses to give by path, one per request. 201 comes after
	// them, and 0 means that the service can't be reached.
	answers map[string][]int
}

func (p *pushService) RoundTrip(r *http.Request) (*http.Response, error) {
	body, err := io.ReadAll(r.Body)
	if err != nil {
		return nil, err
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	path := strings.TrimPrefix(r.URL.String(), "https://web.push.apple.com/")
	p.requests = append(p.requests, request{path, r.Header, body, time.Now()})
	status, reason := http.StatusCreated, "BadMood"
	if left := p.answers[path]; len(left) > 0 {
		status, p.answers[path] = left[0], left[1:]
	}
	if _, hasTopic := r.Header["Topic"]; hasTopic {
		status, reason = http.StatusBadRequest, "BadWebPushTopic"
	}
	if status == 0 {
		return nil, errors.New("no route to host")
	}
	answer := ""
	if status >= 400 {
		answer = `{"reason":"` + reason + `"}`
	}
	return &http.Response{StatusCode: status, Header: http.Header{"Location": {"https://elsewhere.example.com"}}, Body: io.NopCloser(strings.NewReader(answer)), Request: r}, nil
}

// count is for while something may still be sent.
func (p *pushService) count() int {
	p.mu.Lock()
	defer p.mu.Unlock()
	return len(p.requests)
}

type counts struct{ sent, failed, dropped int }

// counter counts for the two kinds at once.
type counter struct {
	mu sync.Mutex
	counts
}

func (c *counter) add(n *int) {
	c.mu.Lock()
	defer c.mu.Unlock()
	*n++
}

func (c *counter) NotificationSent()    { c.add(&c.sent) }
func (c *counter) NotificationFailed()  { c.add(&c.failed) }
func (c *counter) NotificationDropped() { c.add(&c.dropped) }

type fixture struct {
	*Notifier
	t       *testing.T
	service *pushService
	apple   *appleService
	counts  *counter
	db      *db.DB
	// raw is a connection of its own to the same database.
	raw *sql.DB
	log *bytes.Buffer
}

// run gives test a running notifier in a bubble, where time only passes while
// everything waits. The devices are subscribed.
func run(t *testing.T, devices []device, test func(f *fixture)) {
	t.Helper()
	synctest.Test(t, func(t *testing.T) {
		f := &fixture{t: t, service: &pushService{answers: map[string][]int{}}, apple: &appleService{answers: map[string][]answer{}}, counts: &counter{}, log: &bytes.Buffer{}}
		before := slog.Default()
		slog.SetDefault(slog.New(slog.NewTextHandler(f.log, nil)))
		defer slog.SetDefault(before)
		path := filepath.Join(t.TempDir(), "celadon.db")
		f.db = connect(t, path)
		defer func() { _ = f.db.Close() }()
		var err error
		if f.raw, err = sql.Open("sqlite", path); err != nil {
			t.Fatal(err)
		}
		defer func() { _ = f.raw.Close() }()
		f.Notifier = newNotifier(t, f.db, services{f.service, f.apple}, f.counts)
		for _, d := range devices {
			if err := f.Subscribe(t.Context(), d.Subscription); err != nil {
				t.Fatal(err)
			}
		}
		ctx, cancel := context.WithCancel(t.Context())
		done := make(chan struct{})
		go func() {
			defer close(done)
			f.Run(ctx)
		}()
		test(f)
		cancel()
		<-done
		for _, d := range devices {
			for what, secret := range map[string]string{"endpoint": d.Endpoint, "path": strings.TrimPrefix(d.Endpoint, "https://web.push.apple.com"), "p256dh": d.P256dh, "auth": d.Auth, "signing key": f.browsers.push.key.PrivateKey} {
				if strings.Contains(f.log.String(), secret) {
					t.Errorf("the log has the %s:\n%s", what, f.log)
				}
			}
		}
	})
}

// pass lets time pass, and then waits until nothing goes on.
func pass(d time.Duration) {
	time.Sleep(d)
	synctest.Wait()
}

func connect(t *testing.T, path string) *db.DB {
	t.Helper()
	database, err := db.Connect(t.Context(), path)
	if err != nil {
		t.Fatal(err)
	}
	return database
}

// newNotifier sends both ways.
func newNotifier(t *testing.T, database *db.DB, service http.RoundTripper, m Metrics) *Notifier {
	t.Helper()
	address, err := url.Parse(home)
	if err != nil {
		t.Fatal(err)
	}
	n, err := New(t.Context(), Config{DB: database, Address: address, Apple: &apple, Client: &http.Client{Transport: service, Timeout: 30 * time.Second}, Metrics: m})
	if err != nil {
		t.Fatal(err)
	}
	return n
}

func (f *fixture) subscribed() []string {
	f.t.Helper()
	rows, err := f.db.ListSubscriptions(f.t.Context())
	if err != nil {
		f.t.Fatal(err)
	}
	var paths []string
	for _, r := range rows {
		paths = append(paths, strings.TrimPrefix(r.Endpoint, "https://web.push.apple.com/"))
	}
	return paths
}

func (f *fixture) wantCounts(want counts) {
	f.t.Helper()
	if f.counts.counts != want {
		f.t.Errorf("counted %+v, want %+v", f.counts.counts, want)
	}
}

// told returns what each request to d said.
func (f *fixture) told(d device) []string {
	f.t.Helper()
	var told []string
	for _, r := range f.service.requests {
		if !strings.HasSuffix(d.Endpoint, "/"+r.path) {
			continue
		}
		var m struct{ Notification struct{ Title, Body string } }
		if err := json.Unmarshal([]byte(d.decrypt(f.t, r.body)), &m); err != nil {
			f.t.Fatal(err)
		}
		told = append(told, m.Notification.Title+" "+m.Notification.Body)
	}
	return told
}

func (f *fixture) wantTold(d device, want ...string) {
	f.t.Helper()
	if got := f.told(d); !reflect.DeepEqual(got, want) {
		f.t.Errorf("%s was sent %q, want %q", d.Endpoint, got, want)
	}
}

func TestAMessageReachesEveryDevice(t *testing.T) {
	phone, tablet := newDevice(t, "phone"), newDevice(t, "tablet")
	run(t, []device{phone, tablet}, func(f *fixture) {
		f.TicketsCame(1)
		synctest.Wait()
		const want = `{"web_push":8030,"notification":{"title":"A wild ticket appeared!","body":"Use it to catch a pack in the store","navigate":"https://celadon.example.com/?tab=store"}}`
		if len(f.service.requests) != 2 {
			t.Fatalf("%d requests, want one per device", len(f.service.requests))
		}
		for i, d := range []device{phone, tablet} {
			r := f.service.requests[i]
			if got := d.decrypt(t, r.body); got != want {
				t.Errorf("the message is\n%s, want\n%s", got, want)
			}
			for name, want := range map[string]string{"TTL": "86400", "Urgency": "high", "Content-Encoding": "aes128gcm"} {
				if got := r.header.Get(name); got != want {
					t.Errorf("%s is %q, want %q", name, got, want)
				}
			}
			claims := claimsOf(t, r.header.Get("Authorization"), f.PublicKey())
			if claims.Aud != "https://web.push.apple.com" || claims.Sub != home || claims.Exp <= time.Now().Unix() || claims.Exp > time.Now().Add(24*time.Hour).Unix() {
				t.Errorf("the token claims %+v", claims)
			}
		}
		f.wantCounts(counts{sent: 2})
	})
}

type claims struct {
	Aud, Sub string
	Exp      int64
}

func claimsOf(t *testing.T, header, publicKey string) claims {
	t.Helper()
	var jwt, key string
	if _, err := fmt.Sscanf(header, "vapid t=%s k=%s", &jwt, &key); err != nil || key != publicKey {
		t.Fatalf("the Authorization is %q (%v), without the key %s", header, err, publicKey)
	}
	body, err := base64.RawURLEncoding.DecodeString(strings.Split(jwt, ".")[1])
	if err != nil {
		t.Fatal(err)
	}
	var c claims
	if err := json.Unmarshal(body, &c); err != nil {
		t.Fatal(err)
	}
	return c
}

func TestWhatMessagesSay(t *testing.T) {
	phone := newDevice(t, "phone")
	run(t, []device{phone}, func(f *fixture) {
		for _, tell := range []func(){
			func() { f.TicketsCame(1) }, func() { f.TicketsCame(3) }, func() { f.PacksInReach(1) }, func() { f.PacksInReach(2) },
		} {
			tell()
			synctest.Wait()
		}
		f.wantTold(phone,
			"A wild ticket appeared! Use it to catch a pack in the store", "3 wild tickets appeared! Use them to catch packs in the store",
			"Your coins are super effective! You can now buy a pack", "Your coins are super effective! You can now buy 2 packs")
	})
}

func TestATokenIsUsedAgain(t *testing.T) {
	run(t, []device{newDevice(t, "phone"), newDevice(t, "tablet")}, func(f *fixture) {
		tokens := map[string]bool{}
		for range 4 {
			f.TicketsCame(1)
			synctest.Wait()
			pass(50 * time.Minute)
		}
		for _, r := range f.service.requests {
			tokens[r.header.Get("Authorization")] = true
			if c := claimsOf(t, r.header.Get("Authorization"), f.PublicKey()); c.Exp <= r.at.Unix() {
				t.Error("the token had expired")
			}
		}
		if len(f.service.requests) != 8 || len(tokens) != 2 {
			t.Errorf("%d requests with %d tokens, want 8 with 2", len(f.service.requests), len(tokens))
		}
	})
}

func TestFailuresAreTriedAgainWithinAnHour(t *testing.T) {
	phone, tablet := newDevice(t, "phone"), newDevice(t, "tablet")
	run(t, []device{phone, tablet}, func(f *fixture) {
		f.service.answers["phone"] = []int{0, 429, 503}
		f.TicketsCame(1)
		pass(24 * time.Hour)
		if len(f.told(phone)) != 4 || len(f.told(tablet)) != 1 {
			t.Errorf("tried the phone %d times and the tablet %d times", len(f.told(phone)), len(f.told(tablet)))
		}
		f.wantCounts(counts{sent: 2, failed: 3})

		start := time.Now()
		f.service.requests, f.counts.counts = nil, counts{}
		f.service.answers["phone"] = []int{0, 0, 0, 0, 0, 0, 0, 0}
		f.TicketsCame(1)
		pass(24 * time.Hour)
		last := f.service.requests[len(f.service.requests)-1].at
		if len(f.told(phone)) != 5 || last.Sub(start) > time.Hour {
			t.Errorf("tried %d times, for %s", len(f.told(phone)), last.Sub(start))
		}
		f.wantCounts(counts{sent: 1, failed: 5, dropped: 1})
		if got := f.subscribed(); len(got) != 2 {
			t.Errorf("only %v are left", got)
		}
	})
}

func TestANewerMessageTakesThePlaceOfOneThatWaits(t *testing.T) {
	phone := newDevice(t, "phone")
	run(t, []device{phone}, func(f *fixture) {
		f.service.answers["phone"] = []int{0}
		f.PacksInReach(1)
		synctest.Wait()
		// The other kind doesn't wait with it.
		f.TicketsCame(1)
		synctest.Wait()
		f.PacksInReach(2)
		pass(24 * time.Hour)
		f.wantTold(phone,
			"Your coins are super effective! You can now buy a pack", "A wild ticket appeared! Use it to catch a pack in the store",
			"Your coins are super effective! You can now buy 2 packs")
	})
}

func TestADatabaseErrorIsTriedAgain(t *testing.T) {
	phone := newDevice(t, "phone")
	run(t, []device{phone}, func(f *fixture) {
		rename := func(from, to string) {
			if _, err := f.raw.ExecContext(f.t.Context(), "ALTER TABLE "+from+" RENAME TO "+to); err != nil {
				t.Fatal(err)
			}
		}
		rename("push_subscriptions", "hidden")
		f.PacksInReach(1)
		synctest.Wait()
		f.wantTold(phone)
		rename("hidden", "push_subscriptions")
		pass(24 * time.Hour)
		f.wantTold(phone, "Your coins are super effective! You can now buy a pack")
	})
}

func TestADeviceSwitchedOffIsNotTriedAgain(t *testing.T) {
	phone := newDevice(t, "phone")
	run(t, []device{phone}, func(f *fixture) {
		f.service.answers["phone"] = []int{503}
		f.TicketsCame(1)
		synctest.Wait()
		if err := f.Unsubscribe(f.t.Context(), phone.Endpoint); err != nil {
			t.Fatal(err)
		}
		pass(24 * time.Hour)
		f.wantTold(phone, "A wild ticket appeared! Use it to catch a pack in the store")
	})
}

func TestAnExpiredSubscriptionIsDeleted(t *testing.T) {
	for _, status := range []int{http.StatusGone, http.StatusNotFound} {
		phone, tablet := newDevice(t, "phone"), newDevice(t, "tablet")
		run(t, []device{phone, tablet}, func(f *fixture) {
			f.service.answers["phone"] = []int{status}
			f.TicketsCame(1)
			pass(24 * time.Hour)
			if got := f.subscribed(); !reflect.DeepEqual(got, []string{"tablet"}) {
				t.Errorf("after %d, %v are subscribed", status, got)
			}
			if len(f.service.requests) != 2 {
				t.Errorf("after %d, there were %d requests", status, len(f.service.requests))
			}
			f.wantCounts(counts{sent: 1})
		})
	}
}

func TestOtherRefusalsAreLoggedAndNotTriedAgain(t *testing.T) {
	for _, status := range []int{400, 403, 413, 307} {
		run(t, []device{newDevice(t, "phone")}, func(f *fixture) {
			f.service.answers["phone"] = []int{status}
			f.TicketsCame(1)
			pass(24 * time.Hour)
			if len(f.service.requests) != 1 || len(f.subscribed()) != 1 {
				t.Errorf("after %d, there were %d requests, and %v are subscribed", status, len(f.service.requests), f.subscribed())
			}
			if status >= 400 && !strings.Contains(f.log.String(), "BadMood") {
				t.Errorf("Apple's reason isn't in the log:\n%s", f.log)
			}
			f.wantCounts(counts{failed: 1, dropped: 1})
		})
	}
}

// stuck never answers.
type stuck struct{}

func (stuck) RoundTrip(r *http.Request) (*http.Response, error) {
	<-r.Context().Done()
	return nil, r.Context().Err()
}

func TestNewsNeverWaits(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		database := connect(t, filepath.Join(t.TempDir(), "celadon.db"))
		defer func() { _ = database.Close() }()
		n := newNotifier(t, database, stuck{}, &counter{})
		if err := n.Subscribe(t.Context(), newDevice(t, "phone").Subscription); err != nil {
			t.Fatal(err)
		}
		start := time.Now()
		// Before Run, as at the server's start, and while it is stuck.
		n.TicketsCame(1)
		n.TicketsCame(2)
		ctx, cancel := context.WithCancel(t.Context())
		done := make(chan struct{})
		go func() {
			defer close(done)
			n.Run(ctx)
		}()
		synctest.Wait()
		for range 5 {
			n.TicketsCame(1)
			n.PacksInReach(1)
		}
		if waited := time.Since(start); waited != 0 {
			t.Errorf("telling the news took %s", waited)
		}
		cancel()
		<-done
	})
}

func TestTheSigningKeyStays(t *testing.T) {
	path := filepath.Join(t.TempDir(), "celadon.db")
	var keys []db.GetPushKeyRow
	for range 2 {
		database := connect(t, path)
		keys = append(keys, newNotifier(t, database, stuck{}, &counter{}).browsers.push.key)
		if err := database.Close(); err != nil {
			t.Fatal(err)
		}
	}
	if keys[0] != keys[1] || keys[0].PrivateKey == "" {
		t.Error("the key changed with a restart")
	}
	public, err := base64.RawURLEncoding.DecodeString(keys[0].PublicKey)
	if err != nil || len(public) != 65 {
		t.Errorf("the public key is %q", keys[0].PublicKey)
	}
}

func TestOnlyApplesEndpointsAreSaved(t *testing.T) {
	phone := newDevice(t, "phone")
	run(t, []device{phone}, func(f *fixture) {
		save := func(change func(s *Subscription)) error {
			s := phone.Subscription
			change(&s)
			return f.Subscribe(f.t.Context(), s)
		}
		if err := save(func(*Subscription) {}); err != nil {
			t.Errorf("saving it again: %v", err)
		}
		for _, endpoint := range []string{
			"", "http://web.push.apple.com/x", "https://push.apple.com.example.com/x", "https://evilpush.apple.com/x", "https://example.com/.push.apple.com",
			"https://example.com#.push.apple.com", "https://example.com?.push.apple.com", "https://web.push.apple.com@example.com/x", "https://a@web.push.apple.com/x", "https://web.push.apple.com:8443/x",
		} {
			if err := save(func(s *Subscription) { s.Endpoint = endpoint }); !errors.Is(err, ErrInvalid) {
				t.Errorf("saving %q: %v", endpoint, err)
			}
		}
		for name, change := range map[string]func(s *Subscription){
			"no p256dh": func(s *Subscription) { s.P256dh = "" },
			"off curve": func(s *Subscription) {
				s.P256dh = base64.RawURLEncoding.EncodeToString(append([]byte{4}, make([]byte, 64)...))
			},
			"no auth":      func(s *Subscription) { s.Auth = "" },
			"a short auth": func(s *Subscription) { s.Auth = "AAAA" },
		} {
			if err := save(change); !errors.Is(err, ErrInvalid) {
				t.Errorf("saving with %s: %v", name, err)
			}
		}
		if got := f.subscribed(); !reflect.DeepEqual(got, []string{"phone"}) {
			t.Errorf("%v are subscribed", got)
		}
	})
}
