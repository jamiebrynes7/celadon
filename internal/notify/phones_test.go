package notify

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"math/big"
	"net/http"
	"net/url"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"sync"
	"testing"
	"testing/synctest"
	"time"
)

var apple = func() Apple {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		panic(err)
	}
	return Apple{Key: key, KeyID: "ABC123DEFG", TeamID: "DEF123GHIJ", AppID: "com.example.celadon"}
}()

var (
	iPhone = AppDevice{strings.Repeat("0a", 32), "sandbox"}
	other  = AppDevice{strings.Repeat("1b", 32), "production"}
)

// answer is a status with Apple's reason. A status of 0 means no answer.
type answer struct {
	status int
	reason string
}

// appleService is Apple's push service for apps.
type appleService struct {
	mu       sync.Mutex
	requests []appleRequest
	// answers are those to give by token, one per request. 200 comes after them.
	answers map[string][]answer
}

type appleRequest struct {
	method, url string
	header      http.Header
	body        string
	at          time.Time
}

func (a *appleService) RoundTrip(r *http.Request) (*http.Response, error) {
	body, err := io.ReadAll(r.Body)
	if err != nil {
		return nil, err
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	a.requests = append(a.requests, appleRequest{r.Method, r.URL.String(), r.Header, string(body), time.Now()})
	token, next := strings.TrimPrefix(r.URL.Path, "/3/device/"), answer{status: http.StatusOK}
	if left := a.answers[token]; len(left) > 0 {
		next, a.answers[token] = left[0], left[1:]
	}
	if next.status == 0 {
		return nil, errors.New("no route to host")
	}
	text := ""
	if next.reason != "" {
		text = `{"reason":"` + next.reason + `"}`
	}
	return &http.Response{StatusCode: next.status, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(text)), Request: r}, nil
}

// services has each request at the service that it is for.
type services struct {
	web   *pushService
	apple *appleService
}

func (s services) RoundTrip(r *http.Request) (*http.Response, error) {
	if r.URL.Host == "web.push.apple.com" {
		return s.web.RoundTrip(r)
	}
	return s.apple.RoundTrip(r)
}

// runApp is run with these phones saved too. Nothing may tell who they are.
func runApp(t *testing.T, browsers []device, phones []AppDevice, test func(f *fixture)) {
	t.Helper()
	run(t, browsers, func(f *fixture) {
		for _, p := range phones {
			if err := f.SaveAppDevice(f.t.Context(), p); err != nil {
				t.Fatal(err)
			}
		}
		test(f)
		synctest.Wait()
		secrets := []string{f.phones.signed, apple.Key.D.Text(16), base64.RawURLEncoding.EncodeToString(apple.Key.D.Bytes())}
		for _, p := range phones {
			secrets = append(secrets, p.Token)
		}
		for _, secret := range secrets {
			if secret != "" && strings.Contains(f.log.String(), secret) {
				t.Errorf("the log has a secret:\n%s", f.log)
			}
		}
	})
}

func (f *fixture) savedPhones() []AppDevice {
	f.t.Helper()
	rows, err := f.db.ListAppDevices(f.t.Context())
	if err != nil {
		f.t.Fatal(err)
	}
	var phones []AppDevice
	for _, r := range rows {
		phones = append(phones, AppDevice{r.Token, r.Environment})
	}
	return phones
}

// toldPhone returns what each request about p said.
func (f *fixture) toldPhone(p AppDevice) []string {
	f.t.Helper()
	var told []string
	for _, r := range f.apple.requests {
		if !strings.HasSuffix(r.url, "/"+p.Token) {
			continue
		}
		var m struct {
			APS struct{ Alert struct{ Title, Body string } }
		}
		if err := json.Unmarshal([]byte(r.body), &m); err != nil {
			f.t.Fatal(err)
		}
		told = append(told, m.APS.Alert.Title+" "+m.APS.Alert.Body)
	}
	return told
}

func TestEveryMessageReachesTheAppAtTheAddressOfItsBuild(t *testing.T) {
	runApp(t, nil, []AppDevice{iPhone, other}, func(f *fixture) {
		f.TicketsCame(1)
		synctest.Wait()
		f.PacksInReach(2)
		synctest.Wait()
		if outcome, err := f.TestAppDevice(iPhone.Token); err != nil || !outcome.IsTaken {
			t.Errorf("the test ended with %+v, %v", outcome, err)
		}
		sandbox, production := "https://api.sandbox.push.apple.com/3/device/"+iPhone.Token, "https://api.push.apple.com/3/device/"+other.Token
		const (
			ticket = `{"aps":{"alert":{"title":"A wild ticket appeared!","body":"Use it to catch a pack in the store"},"sound":"default"},"tab":"store"}`
			coins  = `{"aps":{"alert":{"title":"Your coins are super effective!","body":"You can now buy 2 packs"},"sound":"default"},"tab":"store"}`
			test   = `{"aps":{"alert":{"title":"A wild test appeared!","body":"Notifications find their way here. Nothing to catch this time"},"sound":"default"},"tab":"store"}`
		)
		want := []struct{ url, body, collapse string }{
			{sandbox, ticket, "tickets"}, {production, ticket, "tickets"}, {sandbox, coins, "coins"}, {production, coins, "coins"}, {sandbox, test, ""},
		}
		if len(f.apple.requests) != len(want) {
			t.Fatalf("%d requests, want %d", len(f.apple.requests), len(want))
		}
		for i, r := range f.apple.requests {
			if r.method != http.MethodPost || r.url != want[i].url || r.body != want[i].body {
				t.Errorf("request %d is %s %s with\n%s, want %+v", i, r.method, r.url, r.body, want[i])
			}
			if got := r.header.Values("apns-collapse-id"); strings.Join(got, " ") != want[i].collapse {
				t.Errorf("request %d collapses into %q, want %q", i, got, want[i].collapse)
			}
			if expires := r.at.Add(24 * time.Hour).Unix(); r.header.Get("apns-expiration") != big.NewInt(expires).String() {
				t.Errorf("it expires at %s, want %d", r.header.Get("apns-expiration"), expires)
			}
			for name, want := range map[string]string{"apns-topic": "com.example.celadon", "apns-push-type": "alert", "apns-priority": "10"} {
				if got := r.header.Get(name); got != want {
					t.Errorf("%s is %q, want %q", name, got, want)
				}
			}
			checkAppleToken(t, r)
		}
		f.wantCounts(counts{sent: 5})
	})
}

// checkAppleToken does what Apple does with the signed token.
func checkAppleToken(t *testing.T, r appleRequest) {
	t.Helper()
	signed, isBearer := strings.CutPrefix(r.header.Get("authorization"), "bearer ")
	parts := strings.Split(signed, ".")
	if !isBearer || len(parts) != 3 {
		t.Fatal("there is no token")
	}
	var decoded [3][]byte
	for i, part := range parts {
		var err error
		if decoded[i], err = base64.RawURLEncoding.DecodeString(part); err != nil {
			t.Fatal(err)
		}
	}
	var header struct{ Alg, Kid string }
	var claims struct {
		Iss string
		Iat int64
	}
	if err := errors.Join(json.Unmarshal(decoded[0], &header), json.Unmarshal(decoded[1], &claims)); err != nil {
		t.Fatal(err)
	}
	if age := r.at.Unix() - claims.Iat; header.Alg != "ES256" || header.Kid != apple.KeyID || claims.Iss != apple.TeamID || age < 0 || age >= 3600 {
		t.Errorf("the token says %+v and %+v, %d seconds later", header, claims, age)
	}
	sum, signature := sha256.Sum256([]byte(parts[0]+"."+parts[1])), decoded[2]
	if len(signature) != 64 || !ecdsa.Verify(&apple.Key.PublicKey, sum[:], new(big.Int).SetBytes(signature[:32]), new(big.Int).SetBytes(signature[32:])) {
		t.Error("the signature is wrong")
	}
}

// Apple refuses a token after an hour, and a new one within 20 minutes of the last.
func TestTheTokenForAppleIsRenewedInTime(t *testing.T) {
	runApp(t, nil, []AppDevice{iPhone, other}, func(f *fixture) {
		first := map[string]time.Time{}
		for range 30 {
			f.TicketsCame(1)
			pass(7 * time.Minute)
		}
		var times []time.Time
		for _, r := range f.apple.requests {
			checkAppleToken(t, r)
			token := r.header.Get("authorization")
			if _, isKnown := first[token]; !isKnown {
				first[token] = r.at
				times = append(times, r.at)
			}
		}
		if len(f.apple.requests) != 60 || len(times) != 5 {
			t.Errorf("%d requests with %d tokens, want 60 with 5", len(f.apple.requests), len(times))
		}
		for i := 1; i < len(times); i++ {
			if age := times[i].Sub(times[i-1]); age < 20*time.Minute {
				t.Errorf("a token was renewed after %s", age)
			}
		}
	})
}

// A monotonic time would say that no time passed while the computer slept. In a
// bubble there is none, so this one is outside.
func TestTheTokensAgeGoesByTheWall(t *testing.T) {
	p := newPhones(nil, &http.Client{}, apple)
	sign := func() string {
		t.Helper()
		if _, err := p.authorization(); err != nil {
			t.Fatal(err)
		}
		return p.signed
	}
	first := sign()
	if p.madeAt != p.madeAt.Round(0) {
		t.Errorf("%s has a monotonic time", p.madeAt)
	}
	p.madeAt = time.Now().Round(0).Add(time.Second)
	if sign() != first {
		t.Error("a clock that was set back a little costs a new token")
	}
	p.madeAt = time.Now().Round(0).Add(time.Hour)
	if sign() == first {
		t.Error("a token from the future is used again")
	}
}

func TestBrowsersAndPhonesAreTriedAgainOnlyWhereItFailed(t *testing.T) {
	browser, well := newDevice(t, "safari"), newDevice(t, "tablet")
	runApp(t, []device{browser, well}, []AppDevice{iPhone, other}, func(f *fixture) {
		f.service.answers["safari"] = []int{503}
		f.apple.answers[iPhone.Token] = []answer{{}, {429, "TooManyRequests"}, {503, "Shutdown"}}
		f.TicketsCame(1)
		pass(24 * time.Hour)
		if got := [4]int{len(f.told(browser)), len(f.told(well)), len(f.toldPhone(iPhone)), len(f.toldPhone(other))}; got != [4]int{2, 1, 4, 1} {
			t.Errorf("they were tried %v times", got)
		}
		f.wantCounts(counts{sent: 4, failed: 4})
	})
}

func TestANewerMessageReplacesOneThatWaitsForApple(t *testing.T) {
	runApp(t, nil, []AppDevice{iPhone}, func(f *fixture) {
		f.apple.answers[iPhone.Token] = []answer{{}}
		f.PacksInReach(1)
		synctest.Wait()
		f.PacksInReach(2)
		pass(24 * time.Hour)
		want := []string{"Your coins are super effective! You can now buy a pack", "Your coins are super effective! You can now buy 2 packs"}
		if got := f.toldPhone(iPhone); !reflect.DeepEqual(got, want) {
			t.Errorf("it was sent %q, want %q", got, want)
		}
	})
}

func TestWhatApplesRefusalsLeadTo(t *testing.T) {
	for _, c := range []struct {
		answer
		tries  int
		counts counts
		isKept bool
	}{
		{answer{410, "Unregistered"}, 1, counts{}, false},
		{answer{410, "ExpiredToken"}, 1, counts{}, false},
		{answer{400, "BadDeviceToken"}, 1, counts{failed: 1, dropped: 1}, true},
		{answer{403, "BadEnvironmentKeyIdInToken"}, 1, counts{failed: 1, dropped: 1}, true},
		{answer{403, "InvalidProviderToken"}, 1, counts{failed: 1, dropped: 1}, true},
		{answer{404, "BadPath"}, 1, counts{failed: 1, dropped: 1}, true},
		{answer{307, ""}, 1, counts{failed: 1, dropped: 1}, true},
		{answer{429, "TooManyProviderTokenUpdates"}, 2, counts{sent: 1, failed: 1}, true},
		{answer{500, "InternalServerError"}, 2, counts{sent: 1, failed: 1}, true},
	} {
		t.Run(c.reason, func(t *testing.T) {
			runApp(t, nil, []AppDevice{iPhone}, func(f *fixture) {
				f.apple.answers[iPhone.Token] = []answer{c.answer}
				f.TicketsCame(1)
				pass(24 * time.Hour)
				if len(f.apple.requests) != c.tries {
					t.Errorf("there were %d requests, want %d", len(f.apple.requests), c.tries)
				}
				if got := len(f.savedPhones()) == 1; got != c.isKept {
					t.Errorf("the phone is kept: %t, want %t", got, c.isKept)
				}
				if !strings.Contains(f.log.String(), c.reason) {
					t.Errorf("Apple's reason isn't in the log:\n%s", f.log)
				}
				f.wantCounts(c.counts)
			})
		})
	}
}

func TestATestThatAppleRefusesSaysWhy(t *testing.T) {
	runApp(t, nil, []AppDevice{iPhone}, func(f *fixture) {
		f.apple.answers[iPhone.Token] = []answer{{403, "BadEnvironmentKeyIdInToken"}, {}, {410, "Unregistered"}}
		for _, want := range []testResult{
			{TestOutcome: TestOutcome{Reason: "BadEnvironmentKeyIdInToken"}}, {err: ErrNoAnswer}, {TestOutcome: TestOutcome{Reason: "Unregistered"}}, {err: ErrNotSubscribed},
		} {
			// In capitals it is the same phone.
			if outcome, err := f.TestAppDevice(strings.ToUpper(iPhone.Token)); outcome != want.TestOutcome || !errors.Is(err, want.err) || err != nil && strings.Contains(err.Error(), iPhone.Token) {
				t.Errorf("the test ended with %+v and %v, want %+v", outcome, err, want)
			}
		}
		if len(f.savedPhones()) != 0 {
			t.Error("a phone that is gone is still saved")
		}
	})
}

func TestAPhoneIsSavedOnce(t *testing.T) {
	runApp(t, nil, []AppDevice{iPhone}, func(f *fixture) {
		if err := f.SaveAppDevice(f.t.Context(), AppDevice{strings.ToUpper(iPhone.Token), "production"}); err != nil {
			t.Fatal(err)
		}
		if got, want := f.savedPhones(), []AppDevice{{iPhone.Token, "production"}}; !slices.Equal(got, want) {
			t.Errorf("%v are saved, want %v", got, want)
		}
		if err := errors.Join(f.RemoveAppDevice(f.t.Context(), strings.ToUpper(iPhone.Token)), f.RemoveAppDevice(f.t.Context(), iPhone.Token)); err != nil {
			t.Fatal(err)
		}
		f.TicketsCame(1)
		pass(time.Hour)
		if len(f.savedPhones()) != 0 || len(f.apple.requests) != 0 {
			t.Error("a phone that was removed is still sent to")
		}
	})
}

// Each way works alone, and only browsers need the key in the database.
func TestOneWayAlone(t *testing.T) {
	address, err := url.Parse(home)
	if err != nil {
		t.Fatal(err)
	}
	for name, c := range map[string]struct {
		address *url.URL
		apple   *Apple
	}{"app": {apple: &apple}, "browsers": {address: address}} {
		t.Run(name, func(t *testing.T) {
			database := connect(t, filepath.Join(t.TempDir(), "celadon.db"))
			defer func() { _ = database.Close() }()
			n, err := New(t.Context(), Config{DB: database, Address: c.address, Apple: c.apple, Client: &http.Client{Transport: stuck{}}, Metrics: &counter{}})
			if err != nil {
				t.Fatal(err)
			}
			if n.SendsToApp() != (name == "app") || n.SendsToBrowsers() != (name == "browsers") {
				t.Errorf("it sends to the app: %t, to browsers: %t", n.SendsToApp(), n.SendsToBrowsers())
			}
			if _, err := database.GetPushKey(t.Context()); (err == nil) != (name == "browsers") {
				t.Errorf("the key in the database: %v", err)
			}
		})
	}
	if none := (*Notifier)(nil); none.SendsToApp() || none.SendsToBrowsers() {
		t.Error("without a notifier, something is sent")
	}
}
