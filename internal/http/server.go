// Package http serves the game, its images and metrics.
package http

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"time"

	"github.com/prometheus/client_golang/prometheus/promhttp"
	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/game"
	"github.com/jamiebrynes7/celadon/internal/images"
	"github.com/jamiebrynes7/celadon/internal/metrics"
	"github.com/jamiebrynes7/celadon/internal/notify"
)

const (
	imagesPath = "/images/"
	masksPath  = "/masks/"
)

type Deps struct {
	Game    *game.Game
	Sets    []*catalogue.Set
	Images  *images.Store
	Web     *Web
	Metrics *metrics.Metrics
	// Notifier is nil if the server sends no notifications.
	Notifier *notify.Notifier
	Now      func() time.Time
}

type Server struct {
	httpServer *http.Server
}

func New(addr string, deps Deps) *Server {
	return &Server{httpServer: &http.Server{
		Addr:              addr,
		Handler:           Handler(deps),
		ReadHeaderTimeout: 30 * time.Second,
		ReadTimeout:       30 * time.Second,
		WriteTimeout:      30 * time.Second,
		IdleTimeout:       120 * time.Second,
	}}
}

// Handler answers all requests of the game, without a server of its own.
func Handler(deps Deps) http.Handler { return loggingMiddleware(newMux(deps)) }

// routes are the requests of the API. TestExamples has an example of what each answers.
func (a *api) routes() map[string]http.HandlerFunc {
	return map[string]http.HandlerFunc{
		"GET /api/home":                          a.home,
		"PUT /api/purchases/{number}":            a.take,
		"PUT /api/packs/{id}/opening":            a.open,
		"GET /api/packs/{id}/opening":            a.opening,
		"PUT /api/packs/{id}/opening/seen":       a.see,
		"PUT /api/packs/{id}/opening/finished":   a.finish,
		"GET /api/collection":                    a.collection,
		"GET /api/collection/{set}":              a.binder,
		"GET /api/notifications/key":             a.notificationKey,
		"PUT /api/notifications/subscription":    a.subscribe,
		"DELETE /api/notifications/subscription": a.unsubscribe,
		"POST /api/notifications/test":           a.testNotification,
		"PUT /api/notifications/device":          a.saveDevice,
		"DELETE /api/notifications/device":       a.removeDevice,
		"POST /api/notifications/device/test":    a.testDevice,
	}
}

func newMux(deps Deps) *http.ServeMux {
	masks := newMasks(deps.Sets)
	api := &api{game: deps.Game, images: deps.Images, masks: masks, notifier: deps.Notifier, now: deps.Now}

	mux := http.NewServeMux()
	for pattern, handler := range api.routes() {
		mux.HandleFunc(pattern, handler)
	}
	mux.HandleFunc("GET "+imagesPath+"{file}", func(w http.ResponseWriter, r *http.Request) {
		deps.Images.ServeFile(w, r, r.PathValue("file"))
	})
	mux.HandleFunc("GET "+masksPath+"{file}", masks.serve)
	mux.Handle("GET /metrics", promhttp.HandlerFor(deps.Metrics.Gatherer(), promhttp.HandlerOpts{}))
	mux.Handle("GET /", deps.Web)
	return mux
}

// Start serves until ctx ends, then shuts down gracefully.
func (s *Server) Start(ctx context.Context) error {
	errCh := make(chan error, 1)
	go func() {
		slog.Info("Server starting", "addr", s.httpServer.Addr)
		if err := s.httpServer.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			errCh <- err
		}
	}()

	select {
	case <-ctx.Done():
	case err := <-errCh:
		return oops.Wrapf(err, "serve")
	}

	shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if err := s.httpServer.Shutdown(shutdownCtx); err != nil {
		slog.Error("Failed to shut down server", "error", err)
	}
	return nil
}
