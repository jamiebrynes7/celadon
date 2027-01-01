package main

import (
	"encoding/json"
	"fmt"
	"net"
	nethttp "net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"testing/fstest"
	"time"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/db"
	"github.com/jamiebrynes7/celadon/internal/game"
	"github.com/jamiebrynes7/celadon/internal/http"
	"github.com/jamiebrynes7/celadon/internal/images"
)

// newTestDemo has no pictures, and downloads none.
func newTestDemo(t *testing.T) *demo {
	t.Helper()
	sets, err := catalogue.Sets()
	if err != nil {
		t.Fatal(err)
	}
	pictures, err := images.Open(t.TempDir(), catalogue.Originals(sets))
	if err != nil {
		t.Fatal(err)
	}
	web, err := http.LoadWeb(fstest.MapFS{"index.html": {Data: []byte("the game")}})
	if err != nil {
		t.Fatal(err)
	}
	d := newDemo(t.TempDir(), sets, web, pictures)
	t.Cleanup(func() {
		if err := d.close(); err != nil {
			t.Error(err)
		}
	})
	return d
}

func request(t *testing.T, d *demo, method, path, body string, wantStatus int) string {
	t.Helper()
	rec := httptest.NewRecorder()
	d.ServeHTTP(rec, httptest.NewRequest(method, path, strings.NewReader(body)))
	if rec.Code != wantStatus {
		t.Fatalf("%s %s: status %d, want %d, body %s", method, path, rec.Code, wantStatus, rec.Body)
	}
	return rec.Body.String()
}

func read[T any](t *testing.T, d *demo, method, path string) T {
	t.Helper()
	var answer T
	if err := json.Unmarshal([]byte(request(t, d, method, path, "", nethttp.StatusOK)), &answer); err != nil {
		t.Fatalf("%s %s: %v", method, path, err)
	}
	return answer
}

type home struct {
	Waiting []struct {
		ID     int64
		IsGift bool
	}
	HalfOpen       []struct{ Cards, Seen int }
	Tickets, Coins int
	Store          struct {
		NextPurchase int
		Lanes        []struct{ Wrapper struct{ ID string } }
	}
	Sync *struct{ IsStale bool }
}

type opening struct {
	Cards []struct {
		ID, Rarity string
		IsNew      bool
	}
}

func getHome(t *testing.T, d *demo) home {
	t.Helper()
	return read[home](t, d, "GET", "/api/home")
}

func begin(t *testing.T, d *demo, situation string) home {
	t.Helper()
	request(t, d, "GET", "/demo/start/"+situation, "", nethttp.StatusOK)
	return getHome(t, d)
}

func open(t *testing.T, d *demo, id int64) opening {
	t.Helper()
	return read[opening](t, d, "PUT", fmt.Sprintf("/api/packs/%d/opening", id))
}

func TestEverySituationStarts(t *testing.T) {
	d := newTestDemo(t)
	names := map[string]bool{}
	for _, s := range situations {
		t.Run(s.name, func(t *testing.T) {
			if names[s.name] || s.about == "" {
				t.Error("its name is taken, or nothing says what it is")
			}
			names[s.name] = true
			first := begin(t, d, s.name)
			request(t, d, "GET", "/api/collection", "", nethttp.StatusOK)
			var cards []opening
			for _, p := range first.Waiting {
				cards = append(cards, open(t, d, p.ID))
			}

			again := begin(t, d, s.name)
			if !reflect.DeepEqual(again, first) {
				t.Errorf("started over it is %+v, and was %+v", again, first)
			}
			// The other way round, because the order mustn't matter.
			for i := len(again.Waiting) - 1; i >= 0; i-- {
				if got := open(t, d, again.Waiting[i].ID); !sameCards(got, cards[i]) {
					t.Errorf("pack %d has %v, and had %v", i, got, cards[i])
				}
			}
		})
	}
}

// sameCards leaves out which of them are new, as that depends on the packs before.
func sameCards(a, b opening) bool {
	if len(a.Cards) != len(b.Cards) {
		return false
	}
	for i := range a.Cards {
		if a.Cards[i].ID != b.Cards[i].ID {
			return false
		}
	}
	return true
}

func TestNewPlayer(t *testing.T) {
	h := begin(t, newTestDemo(t), "new-player")
	if h.Tickets != 1 || h.Coins != 0 || len(h.Waiting)+len(h.HalfOpen) != 0 || h.Store.NextPurchase != 1 {
		t.Errorf("a new player has %+v", h)
	}
}

func TestPacks(t *testing.T) {
	d := newTestDemo(t)
	h := begin(t, d, "packs")
	if len(h.Waiting) != 3 || h.Tickets != 2 {
		t.Fatalf("there is %+v", h)
	}
	// The newest is on top. Buying another one first doesn't change it.
	top := h.Waiting[2].ID
	request(t, d, "PUT", fmt.Sprintf("/api/purchases/%d", h.Store.NextPurchase), `{"set":"base1","payment":"ticket"}`, nethttp.StatusOK)
	cards := open(t, d, top).Cards
	fresh := 0
	for _, c := range cards {
		if c.IsNew {
			fresh++
		}
	}
	if last := cards[len(cards)-1]; last.Rarity != string(catalogue.RareHolo) || !last.IsNew {
		t.Errorf("the last card is %+v, want a new holo", last)
	}
	if fresh < 4 || len(cards)-fresh < 3 {
		t.Errorf("%d of %d cards are new", fresh, len(cards))
	}
}

func TestHalfOpen(t *testing.T) {
	h := begin(t, newTestDemo(t), "half-open")
	if len(h.HalfOpen) != 1 || h.HalfOpen[0].Seen != 4 || h.HalfOpen[0].Cards != 11 || len(h.Waiting) != 1 {
		t.Errorf("there is %+v", h)
	}
}

func TestPiles(t *testing.T) {
	h := begin(t, newTestDemo(t), "piles")
	if len(h.HalfOpen) != 2 || len(h.Waiting) != 7 || len(h.Store.Lanes) != 3 {
		t.Errorf("there is %+v", h)
	}
}

func TestTicket(t *testing.T) {
	d := newTestDemo(t)
	before := begin(t, d, "store")
	for want := 1; want <= 2; want++ {
		request(t, d, "POST", "/demo/ticket", "", nethttp.StatusSeeOther)
		if got := getHome(t, d).Tickets - before.Tickets; got != want {
			t.Errorf("there are %d more tickets, want %d", got, want)
		}
	}
}

func TestOpeningsCanFail(t *testing.T) {
	d := newTestDemo(t)
	path := fmt.Sprintf("/api/packs/%d/opening", begin(t, d, "packs").Waiting[0].ID)
	request(t, d, "POST", "/demo/openings/refuse", "", nethttp.StatusSeeOther)
	request(t, d, "PUT", path, "", nethttp.StatusServiceUnavailable)
	if h := getHome(t, d); len(h.Waiting) != 3 {
		t.Errorf("after a refusal there is %+v", h)
	}
	request(t, d, "POST", "/demo/openings/usual", "", nethttp.StatusSeeOther)
	request(t, d, "PUT", path, "", nethttp.StatusOK)
	request(t, d, "POST", "/demo/openings/nothing", "", nethttp.StatusNotFound)
}

func TestPurchasesCanFail(t *testing.T) {
	d := newTestDemo(t)
	before := begin(t, d, "three-sets")
	if len(before.Store.Lanes) != 3 || before.Tickets != 5 || before.Coins < 5*packPrice || len(before.Waiting) != 0 {
		t.Fatalf("there is %+v", before)
	}
	path := fmt.Sprintf("/api/purchases/%d", before.Store.NextPurchase)
	const body = `{"set": "base1", "payment": "ticket"}`

	request(t, d, "POST", "/demo/purchases/refuse", "", nethttp.StatusSeeOther)
	request(t, d, "PUT", path, body, nethttp.StatusServiceUnavailable)
	if h := getHome(t, d); len(h.Waiting) != 0 || h.Tickets != 5 {
		t.Errorf("after a refusal there is %+v", h)
	}
	request(t, d, "POST", "/demo/purchases/lost", "", nethttp.StatusSeeOther)
	request(t, d, "PUT", path, body, nethttp.StatusGatewayTimeout)
	if h := getHome(t, d); len(h.Waiting) != 1 || h.Tickets != 4 {
		t.Errorf("after a lost answer there is %+v", h)
	}
	request(t, d, "POST", "/demo/purchases/usual", "", nethttp.StatusSeeOther)
	request(t, d, "PUT", path, body, nethttp.StatusOK)
	if h := getHome(t, d); len(h.Waiting) != 1 || h.Tickets != 4 {
		t.Errorf("after asking again there is %+v", h)
	}
	request(t, d, "POST", "/demo/purchases/nothing", "", nethttp.StatusNotFound)
}

func TestTakeOnAnotherDevice(t *testing.T) {
	d := newTestDemo(t)
	before := begin(t, d, "three-sets")
	request(t, d, "POST", "/demo/take/base2", "", nethttp.StatusSeeOther)
	if h := getHome(t, d); len(h.Waiting) != 1 || h.Tickets != 4 {
		t.Errorf("there is %+v", h)
	}
	request(t, d, "PUT", fmt.Sprintf("/api/purchases/%d", before.Store.NextPurchase), `{"set": "base1", "payment": "ticket"}`, nethttp.StatusConflict)
	request(t, d, "POST", "/demo/take/base4", "", nethttp.StatusConflict)
}

func TestStore(t *testing.T) {
	if h := begin(t, newTestDemo(t), "store"); h.Tickets != 5 || h.Coins < 5*packPrice || len(h.Waiting) != 0 {
		t.Errorf("there is %+v", h)
	}
}

func TestBeforeJungle(t *testing.T) {
	d := newTestDemo(t)
	h := begin(t, d, "before-jungle")
	if len(h.Store.Lanes) != 1 || len(h.Waiting) != 1 {
		t.Fatalf("before the pack there is %+v", h)
	}
	open(t, d, h.Waiting[0].ID)
	request(t, d, "PUT", fmt.Sprintf("/api/packs/%d/opening/finished", h.Waiting[0].ID), "", nethttp.StatusNoContent)
	if h := getHome(t, d); len(h.Store.Lanes) != 2 || len(h.Waiting) != 1 || !h.Waiting[0].IsGift {
		t.Errorf("after the pack there is %+v", h)
	}
}

func TestBinders(t *testing.T) {
	d := newTestDemo(t)
	begin(t, d, "binders")
	shelf := read[struct {
		Sets []struct {
			Cards, Owned int
			CanOpen      bool
		}
	}](t, d, "GET", "/api/collection").Sets
	for i, s := range shelf {
		if !s.CanOpen || s.Owned < 20 || (s.Owned == s.Cards) != (i == 0) {
			t.Errorf("binder %d is %+v", i, s)
		}
	}
}

func TestTodoist(t *testing.T) {
	d := newTestDemo(t)
	before := begin(t, d, "new-player")
	if before.Sync.IsStale {
		t.Error("Todoist is broken from the start")
	}
	for want := 1; want <= 2; want++ {
		request(t, d, "POST", "/demo/todoist/complete", "", nethttp.StatusSeeOther)
		if got := getHome(t, d).Coins - before.Coins; got != want*coinsPerTask {
			t.Errorf("%d tasks earned %d coins", want, got)
		}
	}
	request(t, d, "POST", "/demo/todoist/break", "", nethttp.StatusSeeOther)
	if !getHome(t, d).Sync.IsStale {
		t.Error("a broken Todoist looks fine")
	}
	request(t, d, "POST", "/demo/todoist/repair", "", nethttp.StatusSeeOther)
	if getHome(t, d).Sync.IsStale {
		t.Error("Todoist still looks broken")
	}

	if begin(t, d, "without-todoist").Sync != nil {
		t.Error("a server without Todoist tells how its sync is going")
	}
	request(t, d, "POST", "/demo/todoist/complete", "", nethttp.StatusConflict)
	request(t, d, "GET", "/demo", "", nethttp.StatusOK)
}

func TestPlayerKeepsItsWishes(t *testing.T) {
	sets, err := catalogue.Sets()
	if err != nil {
		t.Fatal(err)
	}
	plain := sets[0].OfRarity(catalogue.Common)[:perPack]
	withHolo := func(cards []catalogue.Card, _ func(catalogue.Card) bool) bool { return hasHolo(cards) }
	withoutHolo := func(cards []catalogue.Card, _ func(catalogue.Card) bool) bool { return !hasHolo(cards) }
	open := func(p *player, n int) {
		for range n {
			p.collected("base1", plain)
		}
	}
	wait := func(p *player, n int, wish wish) {
		for range n {
			p.waiting("base1", wish)
		}
	}
	for name, test := range map[string]struct {
		prepare func(p *player)
		isKept  bool
	}{
		"as many without a holo as can be": {func(p *player) { open(p, game.MaxWithoutHolo-1); wait(p, 1, withoutHolo) }, true},
		"a holo that the game puts in":     {func(p *player) { open(p, game.MaxWithoutHolo); wait(p, 1, withoutHolo) }, false},
		"the same among waiting packs":     {func(p *player) { wait(p, game.MaxWithoutHolo+1, withoutHolo) }, false},
		"a holo pack opened after them":    {func(p *player) { wait(p, 1, withHolo); wait(p, game.MaxWithoutHolo, withoutHolo) }, false},
		"a big pile with holos":            {func(p *player) { wait(p, 2*game.MaxWithoutHolo, withHolo) }, true},
		"a pack opened after one waits":    {func(p *player) { wait(p, 1, withHolo); open(p, 1) }, false},
	} {
		t.Run(name, func(t *testing.T) {
			database, err := db.Connect(t.Context(), filepath.Join(t.TempDir(), "demo.db"))
			if err != nil {
				t.Fatal(err)
			}
			defer func() { _ = database.Close() }()
			p := newPlayer(t.Context(), database.Queries, sets, time.Now())
			if test.prepare(p); (p.err == nil) != test.isKept {
				t.Errorf("got the error %v, and whether the wishes are kept should be %t", p.err, test.isKept)
			}
		})
	}
}

func TestIgnoresTheSettingsOfTheServer(t *testing.T) {
	todoist := httptest.NewServer(nethttp.HandlerFunc(func(_ nethttp.ResponseWriter, r *nethttp.Request) {
		t.Errorf("Todoist was asked for %s", r.URL)
	}))
	defer todoist.Close()
	real := filepath.Join(t.TempDir(), "celadon.db")
	t.Setenv("CELADON_DB", real)
	t.Setenv("CELADON_TODOIST_URL", todoist.URL)
	t.Setenv("CELADON_TODOIST_TOKEN", "secret")
	t.Setenv("CELADON_PUBLIC_URL", "https://celadon.example.com")

	d := newTestDemo(t)
	begin(t, d, "store")
	request(t, d, "POST", "/demo/todoist/complete", "", nethttp.StatusSeeOther)
	if _, err := os.Stat(real); !os.IsNotExist(err) {
		t.Errorf("the database of the settings was touched: %v", err)
	}
	if key := request(t, d, "GET", "/api/notifications/key", "", nethttp.StatusOK); strings.Contains(key, "publicKey") {
		t.Errorf("devices can subscribe with %s", key)
	}
}

func TestListensOnThisComputerOnly(t *testing.T) {
	first, err := listen(0)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = first.Close() }()
	// Whether or not the usual port was free, now it isn't.
	second, err := listen(0)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = second.Close() }()
	for _, l := range []net.Listener{first, second} {
		if !l.Addr().(*net.TCPAddr).IP.IsLoopback() {
			t.Errorf("it listens on %s", l.Addr())
		}
	}
	if taken, err := listen(second.Addr().(*net.TCPAddr).Port); err == nil {
		_ = taken.Close()
		t.Error("a port that was asked for and is taken gives another one")
	}
}

func TestPage(t *testing.T) {
	d := newTestDemo(t)
	begin(t, d, "store")
	page := request(t, d, "GET", "/demo", "", nethttp.StatusOK)
	for _, s := range situations {
		if !strings.Contains(page, `href="/demo/start/`+s.name+`"`) {
			t.Errorf("the page has no link to %s", s.name)
		}
	}
	if request(t, d, "GET", "/", "", nethttp.StatusOK) != "the game" {
		t.Error("the game isn't at /")
	}
	request(t, d, "GET", "/demo/start/nothing", "", nethttp.StatusNotFound)
	if getHome(t, d).Tickets != 5 {
		t.Error("an unknown situation ended the one before")
	}
}
