package main

import (
	"context"
	_ "embed"
	"errors"
	"fmt"
	"html/template"
	"log/slog"
	nethttp "net/http"
	"net/http/httptest"
	"path/filepath"
	"slices"
	"strconv"
	"sync"
	"sync/atomic"
	"time"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/db"
	"github.com/jamiebrynes7/celadon/internal/game"
	"github.com/jamiebrynes7/celadon/internal/http"
	"github.com/jamiebrynes7/celadon/internal/images"
	"github.com/jamiebrynes7/celadon/internal/metrics"
	"github.com/jamiebrynes7/celadon/internal/todoist"
)

const (
	// demoPath has everything that the game itself doesn't.
	demoPath = "/demo"
	// What the game costs and earns by default.
	coinsPerTask, packPrice = 12, 60
)

// demo serves the game in one situation at a time, and the page to change that.
type demo struct {
	dir      string
	sets     []*catalogue.Set
	web      *http.Web
	pictures *images.Store
	mux      *nethttp.ServeMux

	// mu is held for reading by whoever uses the play.
	mu   sync.RWMutex
	play *play
	// plays counts them, for the names of their databases.
	plays int
}

func newDemo(dir string, sets []*catalogue.Set, web *http.Web, pictures *images.Store) *demo {
	d := &demo{dir: dir, sets: sets, web: web, pictures: pictures, mux: nethttp.NewServeMux()}
	d.mux.HandleFunc("GET "+demoPath, d.servePage)
	d.mux.HandleFunc("GET "+demoPath+"/start/{situation}", d.serveStart)
	d.mux.HandleFunc("POST "+demoPath+"/todoist/{action}", d.serveTodoist)
	d.mux.HandleFunc("POST "+demoPath+"/ticket", d.serveTicket)
	d.mux.HandleFunc("POST "+demoPath+"/openings/{answer}", d.serveOpenings)
	d.mux.HandleFunc("POST "+demoPath+"/purchases/{answer}", d.servePurchases)
	d.mux.HandleFunc("POST "+demoPath+"/take/{set}", d.serveTake)
	d.mux.HandleFunc("/", func(w nethttp.ResponseWriter, r *nethttp.Request) {
		d.mu.RLock()
		defer d.mu.RUnlock()
		d.play.handler.ServeHTTP(w, r)
	})
	return d
}

func (d *demo) ServeHTTP(w nethttp.ResponseWriter, r *nethttp.Request) { d.mux.ServeHTTP(w, r) }

// start begins a situation from its beginning. If that fails, the play before it goes on.
func (d *demo) start(ctx context.Context, name string) error {
	s, ok := findSituation(name)
	if !ok {
		return oops.Errorf("there is no situation %q", name)
	}
	d.mu.Lock()
	defer d.mu.Unlock()
	d.plays++
	next, err := d.newPlay(ctx, s, filepath.Join(d.dir, fmt.Sprintf("%d.db", d.plays)))
	if err != nil {
		return oops.Wrapf(err, "prepare the situation %q", name)
	}
	before := d.play
	d.play = next
	if before != nil {
		return before.close()
	}
	return nil
}

func (d *demo) close() error {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.play == nil {
		return nil
	}
	return d.play.close()
}

// play is a situation from when it was started, with a database of its own.
type play struct {
	situation situation
	db        *db.DB
	game      *game.Game
	luck      *luck
	// seeds has what decides the cards of packs, by their ID, if a situation chose them.
	seeds map[int64]uint64
	// opens answers a request to open a pack, or to carry on with one.
	opens atomic.Int32
	// sells answers a request to take a pack from the store.
	sells   atomic.Int32
	handler nethttp.Handler
	stop    func()

	todoist *madeUpTodoist
	// syncer is nil in a situation without Todoist.
	syncer *todoist.Syncer
}

// How a play answers a request for an opening.
const (
	opensUsually = iota
	// opensLate takes as long as a bad connection may.
	opensLate
	opensNever
)

// openings has their names, as in the links that choose them.
var openings = [...]string{opensUsually: "usual", opensLate: "late", opensNever: "refuse"}

// takes is how long they have the player wait. A refusal comes once the ball has shut.
var takes = [...]time.Duration{opensLate: 6 * time.Second, opensNever: 1500 * time.Millisecond}

// How a play answers a purchase.
const (
	sellsUsually = iota
	sellsLate
	// sellsSilently takes the pack, but the answer is lost.
	sellsSilently
	sellsNever
)

// purchases has their names, as in the links that choose them.
var purchases = [...]string{sellsUsually: "usual", sellsLate: "late", sellsSilently: "lost", sellsNever: "refuse"}

func (d *demo) newPlay(ctx context.Context, s situation, path string) (_ *play, err error) {
	database, err := db.Connect(ctx, path)
	if err != nil {
		return nil, oops.Wrapf(err, "make a database")
	}
	defer func() {
		if err != nil {
			err = errors.Join(err, database.Close())
		}
	}()
	var seeds map[int64]uint64
	var hasTodoist bool
	if err := database.WithTx(ctx, func(q *db.Queries) error {
		p := newPlayer(ctx, q, d.sets, time.Now())
		s.prepare(p)
		seeds = p.seeds
		hasTodoist = p.hasTodoist
		return p.err
	}); err != nil {
		return nil, err
	}

	location, err := time.LoadLocation("Europe/London")
	if err != nil {
		return nil, oops.Wrapf(err, "load the time zone")
	}
	p := &play{situation: s, db: database, luck: newLuck(1), seeds: seeds, todoist: &madeUpTodoist{}}
	// There is no News, so nothing would be sent to a device.
	p.game = game.New(game.Config{
		DB: database, Sets: d.sets, Rand: p.luck, Now: time.Now, Location: location,
		CoinsPerTask: coinsPerTask, PackPrice: packPrice, HasTodoist: hasTodoist, Metrics: noMetrics{},
	})
	if err := p.game.Start(ctx); err != nil {
		return nil, err
	}
	if hasTodoist {
		p.syncer = todoist.NewSyncer(todoist.NewClient("http://todoist.invalid", "made-up", &nethttp.Client{Transport: p.todoist}), p.game, noMetrics{})
		p.syncer.Sync(ctx)
	}

	// Without a Notifier it has no key to subscribe with, and sends nothing.
	server := http.Handler(http.Deps{Game: p.game, Sets: d.sets, Images: d.pictures, Web: d.web, Metrics: metrics.New(d.pictures.Counts), Now: time.Now})
	mux := nethttp.NewServeMux()
	opening := func(w nethttp.ResponseWriter, r *nethttp.Request) {
		opens := p.opens.Load()
		select {
		case <-time.After(takes[opens]):
		case <-r.Context().Done():
			return
		}
		if opens == opensNever {
			nethttp.Error(w, "The demo was told to open nothing", nethttp.StatusServiceUnavailable)
			return
		}
		if r.Method == nethttp.MethodPut {
			p.decide(r.PathValue("id"))
		}
		server.ServeHTTP(w, r)
	}
	mux.HandleFunc("PUT /api/packs/{id}/opening", opening)
	mux.HandleFunc("GET /api/packs/{id}/opening", opening)
	mux.HandleFunc("PUT /api/purchases/{number}", func(w nethttp.ResponseWriter, r *nethttp.Request) {
		switch p.sells.Load() {
		case sellsLate:
			select {
			case <-time.After(takes[opensLate]):
			case <-r.Context().Done():
				return
			}
		case sellsSilently:
			server.ServeHTTP(httptest.NewRecorder(), r)
			nethttp.Error(w, "The demo was told to lose the answer", nethttp.StatusGatewayTimeout)
			return
		case sellsNever:
			nethttp.Error(w, "The demo was told to sell nothing", nethttp.StatusServiceUnavailable)
			return
		}
		server.ServeHTTP(w, r)
	})
	mux.Handle("/", server)
	p.handler = mux

	jobsCtx, cancel := context.WithCancel(context.Background())
	var jobs sync.WaitGroup
	jobs.Go(func() { p.game.RunDaily(jobsCtx) })
	if hasTodoist {
		jobs.Go(func() { p.syncer.Run(jobsCtx) })
	}
	p.stop = func() {
		cancel()
		jobs.Wait()
	}
	return p, nil
}

// decide makes a pack hold the same cards whenever it is opened, whatever was
// opened or bought before it.
func (p *play) decide(pack string) {
	id, err := strconv.ParseInt(pack, 10, 64)
	if err != nil {
		return
	}
	seed, ok := p.seeds[id]
	if !ok {
		seed = uint64(id)
	}
	p.luck.seed(seed)
}

func (p *play) close() error {
	p.stop()
	return oops.Wrapf(p.db.Close(), "close the database")
}

// breakTodoist makes it look as if Todoist stopped answering two hours ago.
func (p *play) breakTodoist(ctx context.Context) error {
	// A read that is under way would save its own time, so this waits for it. The next one
	// by itself is minutes away. It comes before the break, so that the log has no error.
	p.syncer.Sync(ctx)
	p.todoist.setBroken(true)
	_, err := p.db.SaveTodoistSync(ctx, time.Now().Add(-2*time.Hour).Unix())
	return oops.Wrapf(err, "set the last sync back")
}

//go:embed page.html
var pageSource string

var page = template.Must(template.New("page").Parse(pageSource))

func (d *demo) servePage(w nethttp.ResponseWriter, r *nethttp.Request) {
	type entry struct {
		Name, About, Link string
		IsOn              bool
	}
	d.mu.RLock()
	defer d.mu.RUnlock()
	home, err := d.play.game.Home(r.Context())
	if err != nil {
		fail(w, err)
		return
	}
	var entries []entry
	for _, s := range situations {
		entries = append(entries, entry{Name: s.name, About: s.about, Link: demoPath + "/start/" + s.name, IsOn: s.name == d.play.situation.name})
	}
	d.play.todoist.mu.Lock()
	isBroken := d.play.todoist.isBroken
	d.play.todoist.mu.Unlock()

	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	if err := page.Execute(w, map[string]any{
		"Situations": entries, "HasTodoist": d.play.syncer != nil, "IsTodoistBroken": isBroken, "Coins": coinsPerTask,
		"Opens": openings[d.play.opens.Load()], "Sells": purchases[d.play.sells.Load()], "Lanes": home.Store.Lanes,
	}); err != nil {
		slog.Error("Write the page", "error", err)
	}
}

// started goes to the game once the browser has forgotten the play before, such
// as which sets it saw arrive.
const started = `<!doctype html><title>Celadon’s demo</title><script>localStorage.clear(); sessionStorage.clear(); location.replace('/')</script>`

func (d *demo) serveStart(w nethttp.ResponseWriter, r *nethttp.Request) {
	name := r.PathValue("situation")
	if _, ok := findSituation(name); !ok {
		nethttp.Error(w, fmt.Sprintf("There is no situation %q. %s lists them", name, demoPath), nethttp.StatusNotFound)
		return
	}
	if err := d.start(r.Context(), name); err != nil {
		fail(w, err)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	_, _ = w.Write([]byte(started))
}

func (d *demo) serveTodoist(w nethttp.ResponseWriter, r *nethttp.Request) {
	d.mu.RLock()
	defer d.mu.RUnlock()
	p := d.play
	if p.syncer == nil {
		nethttp.Error(w, "This situation has no Todoist", nethttp.StatusConflict)
		return
	}
	switch r.PathValue("action") {
	case "complete":
		p.todoist.complete()
		p.syncer.Sync(r.Context())
	case "break":
		if err := p.breakTodoist(r.Context()); err != nil {
			fail(w, err)
			return
		}
	case "repair":
		p.todoist.setBroken(false)
		p.syncer.Sync(r.Context())
	default:
		nethttp.NotFound(w, r)
		return
	}
	nethttp.Redirect(w, r, demoPath, nethttp.StatusSeeOther)
}

// serveTicket grants one more, as if another day had begun.
func (d *demo) serveTicket(w nethttp.ResponseWriter, r *nethttp.Request) {
	d.mu.RLock()
	defer d.mu.RUnlock()
	now := time.Now()
	if err := d.play.db.InsertTicket(r.Context(), db.InsertTicketParams{Source: sourceDemo, SourceKey: now.Format(time.RFC3339Nano), Amount: 1, CreatedAt: now.Unix()}); err != nil {
		fail(w, oops.Wrapf(err, "grant a ticket"))
		return
	}
	nethttp.Redirect(w, r, demoPath, nethttp.StatusSeeOther)
}

func (d *demo) serveOpenings(w nethttp.ResponseWriter, r *nethttp.Request) {
	d.choose(w, r, openings[:], func(p *play) *atomic.Int32 { return &p.opens })
}

func (d *demo) servePurchases(w nethttp.ResponseWriter, r *nethttp.Request) {
	d.choose(w, r, purchases[:], func(p *play) *atomic.Int32 { return &p.sells })
}

// choose has the play answer as the link says from now on.
func (d *demo) choose(w nethttp.ResponseWriter, r *nethttp.Request, answers []string, chosen func(*play) *atomic.Int32) {
	d.mu.RLock()
	defer d.mu.RUnlock()
	i := slices.Index(answers, r.PathValue("answer"))
	if i < 0 {
		nethttp.NotFound(w, r)
		return
	}
	chosen(d.play).Store(int32(i))
	nethttp.Redirect(w, r, demoPath, nethttp.StatusSeeOther)
}

// serveTake uses a ticket for the pack in front of a set's lane, as another of the player's devices would.
func (d *demo) serveTake(w nethttp.ResponseWriter, r *nethttp.Request) {
	d.mu.RLock()
	defer d.mu.RUnlock()
	home, err := d.play.game.Home(r.Context())
	if err != nil {
		fail(w, err)
		return
	}
	if _, err := d.play.game.TakePack(r.Context(), home.Store.NextPurchase, r.PathValue("set"), game.WithTicket); err != nil {
		nethttp.Error(w, err.Error(), nethttp.StatusConflict)
		return
	}
	nethttp.Redirect(w, r, demoPath, nethttp.StatusSeeOther)
}

func fail(w nethttp.ResponseWriter, err error) {
	slog.Error("Serve the demo", "error", err)
	nethttp.Error(w, err.Error(), nethttp.StatusInternalServerError)
}
