package images

import (
	"bytes"
	"cmp"
	"context"
	"image"
	_ "image/jpeg" // the formats originals come in
	_ "image/png"
	"io"
	"log/slog"
	"net/http"
	"os"
	"path/filepath"
	"sync"
	"time"

	"github.com/samber/oops"
)

const (
	concurrency = 4
	maxBytes    = 20 << 20

	// The originals of cards and packs are between 470 and 960 wide.
	defaultMinSide, maxSide = 300, 4000

	firstPause, longestPause = time.Minute, 6 * time.Hour
)

// Convert makes a WebP at out from the image file at in.
type Convert func(ctx context.Context, in, out string, v Version) error

// Metrics records downloads and conversions that failed.
type Metrics interface {
	ImageFailed()
}

// Fetcher fills a Store.
type Fetcher struct {
	store   *Store
	client  *http.Client
	convert Convert
	metrics Metrics
}

func NewFetcher(store *Store, client *http.Client, convert Convert, m Metrics) *Fetcher {
	return &Fetcher{store: store, client: client, convert: convert, metrics: m}
}

// Run fetches whatever the store is missing, and returns once nothing is or
// ctx ends. Images that fail are tried again after a pause, which doubles
// each time.
func (f *Fetcher) Run(ctx context.Context) {
	pause := firstPause
	for {
		missing := f.store.missing()
		if len(missing) == 0 {
			slog.InfoContext(ctx, "All images are ready")
			return
		}
		slog.InfoContext(ctx, "Fetching images", "originals", len(missing))
		f.fetchAll(ctx, missing)

		if left := len(f.store.missing()); left > 0 && ctx.Err() == nil {
			slog.WarnContext(ctx, "Some images failed, trying them again later", "originals", left, "pause", pause)
			select {
			case <-ctx.Done():
			case <-time.After(pause):
			}
			pause = min(pause*2, longestPause)
		}
		if ctx.Err() != nil {
			return
		}
	}
}

// FetchMissing tries once to fetch whatever the store is missing.
func (f *Fetcher) FetchMissing(ctx context.Context) { f.fetchAll(ctx, f.store.missing()) }

func (f *Fetcher) fetchAll(ctx context.Context, originals []Original) {
	queue := make(chan Original)
	var wg sync.WaitGroup
	for range concurrency {
		wg.Go(func() {
			for o := range queue {
				// A shutdown isn't the image's failure.
				if err := f.fetch(ctx, o); err != nil && ctx.Err() == nil {
					f.metrics.ImageFailed()
					slog.WarnContext(ctx, "Fetching image failed", "url", o.URL, "error", err)
				}
			}
		})
	}
	for _, o := range originals {
		if ctx.Err() != nil {
			break
		}
		queue <- o
	}
	close(queue)
	wg.Wait()
}

func (f *Fetcher) fetch(ctx context.Context, o Original) error {
	data, err := f.download(ctx, o.URL)
	if err != nil {
		return err
	}
	if err := checkImage(data, cmp.Or(o.MinSide, defaultMinSide)); err != nil {
		return err
	}

	work, err := os.MkdirTemp(f.store.workDir(), "")
	if err != nil {
		return oops.Wrapf(err, "create work folder")
	}
	defer func() { _ = os.RemoveAll(work) }()
	in := filepath.Join(work, "original")
	if err := os.WriteFile(in, data, 0o644); err != nil {
		return oops.Wrapf(err, "save original")
	}

	for _, v := range o.Versions {
		out := filepath.Join(work, v.fileName(o.URL))
		if err := f.convert(ctx, in, out, v); err != nil {
			return oops.Wrapf(err, "convert to %s", v.Name)
		}
		final := filepath.Join(f.store.dir, filepath.Base(out))
		if err := os.Rename(out, final); err != nil {
			return oops.Wrapf(err, "store %s", v.Name)
		}
		if err := f.store.add(v.Name, final); err != nil {
			return oops.Wrapf(err, "store %s", v.Name)
		}
	}
	return nil
}

func (f *Fetcher) download(ctx context.Context, url string) ([]byte, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return nil, oops.Wrapf(err, "create request")
	}
	resp, err := f.client.Do(req)
	if err != nil {
		return nil, oops.Wrapf(err, "download")
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode != http.StatusOK {
		return nil, oops.Errorf("download: status %d", resp.StatusCode)
	}

	data, err := io.ReadAll(io.LimitReader(resp.Body, maxBytes+1))
	if err != nil {
		return nil, oops.Wrapf(err, "download")
	}
	if len(data) > maxBytes {
		return nil, oops.Errorf("download is over %d bytes", maxBytes)
	}
	return data, nil
}

// checkImage rejects anything but a whole image of a sensible size, such as an
// error page or a placeholder that came with status 200.
func checkImage(data []byte, minSide int) error {
	// The size is checked before decoding, which allocates that much memory.
	cfg, _, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil {
		return oops.Wrapf(err, "download isn't an image")
	}
	if min(cfg.Width, cfg.Height) < minSide || max(cfg.Width, cfg.Height) > maxSide {
		return oops.Errorf("download is an image of %dx%d", cfg.Width, cfg.Height)
	}
	if _, _, err := image.Decode(bytes.NewReader(data)); err != nil {
		return oops.Wrapf(err, "download is a broken image")
	}
	return nil
}
