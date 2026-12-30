package main

import (
	"context"
	"fmt"
	"log/slog"
	"math/rand/v2"
	nethttp "net/http"
	"os"
	"os/signal"
	"sync"
	"syscall"
	"time"
	_ "time/tzdata" // Europe/London without relying on the image's zoneinfo

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/db"
	"github.com/jamiebrynes7/celadon/internal/game"
	"github.com/jamiebrynes7/celadon/internal/http"
	"github.com/jamiebrynes7/celadon/internal/images"
	"github.com/jamiebrynes7/celadon/internal/metrics"
	"github.com/jamiebrynes7/celadon/internal/notify"
	"github.com/jamiebrynes7/celadon/internal/todoist"
)

func main() {
	cfg, err := LoadConfig()
	if err != nil {
		fmt.Fprintf(os.Stderr, "error: %v\n", err)
		os.Exit(1)
	}

	slog.SetDefault(slog.New(slog.NewTextHandler(os.Stderr, cfg.SlogHandlerOptions())))

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	if err := run(ctx, cfg); err != nil {
		fmt.Fprintf(os.Stderr, "error: %v\n", err)
		os.Exit(1)
	}
}

func run(ctx context.Context, cfg *Config) error {
	sets, err := catalogue.Sets()
	if err != nil {
		return oops.Wrapf(err, "load the sets")
	}
	web, err := http.LoadWeb(os.DirFS(cfg.WebDir))
	if err != nil {
		return oops.Wrapf(err, "load CELADON_WEB_DIR")
	}
	store, err := images.Open(cfg.ImageDir, catalogue.Originals(sets))
	if err != nil {
		return oops.Wrapf(err, "open CELADON_IMAGE_DIR")
	}

	database, err := db.Connect(ctx, cfg.DBPath)
	if err != nil {
		return oops.Wrapf(err, "open CELADON_DB")
	}
	defer func() {
		if err := database.Close(); err != nil {
			slog.Error("Close database", "error", err)
		}
	}()

	m := metrics.New(store.Counts)
	fetcher := images.NewFetcher(store, &nethttp.Client{Timeout: time.Minute}, images.Cwebp, m)
	hasTodoist := cfg.TodoistToken != ""
	if !hasTodoist {
		slog.Info("CELADON_TODOIST_TOKEN isn't set, so tasks don't earn coins")
	}
	var news game.News
	var notifier *notify.Notifier
	if cfg.Address == nil {
		slog.Info("CELADON_PUBLIC_URL isn't set, so there are no notifications")
	} else {
		notifier, err = notify.New(ctx, notify.Config{DB: database, Address: cfg.Address, Client: &nethttp.Client{Timeout: 30 * time.Second}, Metrics: m})
		if err != nil {
			return oops.Wrapf(err, "set up notifications")
		}
		news = notifier
	}
	packs := game.New(game.Config{
		DB: database, Sets: sets, Rand: globalRand{}, Now: time.Now, Location: cfg.Location,
		CoinsPerTask: cfg.CoinsPerTask, PackPrice: cfg.PackPrice, HasTodoist: hasTodoist, Metrics: m, News: news,
	})
	// Before anything is served, so that the first look at home has every ticket.
	if err := packs.GrantDaily(ctx); err != nil {
		return oops.Wrapf(err, "grant daily tickets")
	}
	if err := packs.UnlockSets(ctx); err != nil {
		return oops.Wrapf(err, "unlock sets")
	}
	if err := packs.PayOldDuplicates(ctx); err != nil {
		return oops.Wrapf(err, "pay for old duplicates")
	}
	server := http.New(cfg.Addr, http.Deps{Game: packs, Sets: sets, Images: store, Web: web, Metrics: m, Notifier: notifier, Now: time.Now})

	// If the server fails, stop the jobs too.
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()

	var jobs sync.WaitGroup
	jobs.Go(func() { fetcher.Run(ctx) })
	jobs.Go(func() { packs.RunDaily(ctx) })
	if notifier != nil {
		jobs.Go(func() { notifier.Run(ctx) })
	}
	if hasTodoist {
		syncer := todoist.NewSyncer(todoist.NewClient(cfg.TodoistURL, cfg.TodoistToken, &nethttp.Client{Timeout: 30 * time.Second}), packs, m)
		jobs.Go(func() { syncer.Run(ctx) })
	}

	err = server.Start(ctx)
	cancel()
	jobs.Wait()

	return err
}

// globalRand is math/rand/v2's own source, which is randomly seeded and safe
// for concurrent use.
type globalRand struct{}

func (globalRand) Uint64() uint64 { return rand.Uint64() }
