package main

import (
	"context"
	"errors"
	"fmt"
	nethttp "net/http"
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
	"time"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/images"
)

const (
	// stalled is how long no new picture may come until the demo gives up on the rest.
	stalled = 45 * time.Second
	// timeout is for one picture. It is shorter, so that the log says what went wrong before that.
	timeout = 40 * time.Second
)

// openPictures downloads what the folder doesn't have yet, which takes cwebp. If
// some don't come, it is an error if all are needed, and otherwise the demo does
// without them. All demos of this computer share the folder, and take turns here:
// images.Open clears the work of others.
func openPictures(ctx context.Context, dir string, originals []images.Original, needsAll bool) (*images.Store, error) {
	unlock, err := lock(ctx, dir)
	if err != nil {
		return nil, err
	}
	defer unlock()
	store, err := images.Open(dir, originals)
	if err != nil {
		return nil, oops.Wrapf(err, "open the pictures")
	}
	if _, missing := store.Counts(); missing > 0 {
		if _, err := exec.LookPath("cwebp"); err != nil {
			return nil, oops.Wrapf(err, "%d pictures are missing, and cwebp is needed to make them. `nix develop` has it", missing)
		}
		fmt.Fprintf(os.Stderr, "Downloading %d pictures to %s, which takes a few minutes the first time\n", missing, dir)
		download(ctx, store)
		if _, missing := store.Counts(); missing > 0 && ctx.Err() == nil {
			if needsAll {
				return nil, oops.Errorf("%d pictures didn't come. What went wrong is above", missing)
			}
			fmt.Fprintf(os.Stderr, "warning: %d pictures are missing, and the demo does without them. The next one tries again\n", missing)
		}
	}
	return store, ctx.Err()
}

// download tries every picture once. It gives up earlier if no more come.
func download(ctx context.Context, store *images.Store) {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	done := make(chan struct{})
	go func() {
		defer close(done)
		images.NewFetcher(store, &nethttp.Client{Timeout: timeout}, images.Cwebp, noMetrics{}).FetchMissing(ctx)
	}()

	tick := time.NewTicker(time.Second)
	defer tick.Stop()
	ready, _ := store.Counts()
	since := time.Now()
	for {
		select {
		case <-done:
			return
		case <-tick.C:
		}
		if now, _ := store.Counts(); now != ready {
			ready, since = now, time.Now()
		} else if time.Since(since) > stalled {
			cancel()
			<-done
			return
		}
	}
}

// lock waits until no other demo has the folder. The system also unlocks it if
// the demo is killed.
func lock(ctx context.Context, dir string) (unlock func(), err error) {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return nil, oops.Wrapf(err, "make the folder for pictures")
	}
	file, err := os.OpenFile(filepath.Join(dir, "lock"), os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		return nil, oops.Wrapf(err, "open the lock of the pictures")
	}
	// Another demo that only opens them is done in an instant, which isn't worth a word.
	const tick, patience = 200 * time.Millisecond, 2 * time.Second
	for waited := time.Duration(0); ; waited += tick {
		err := syscall.Flock(int(file.Fd()), syscall.LOCK_EX|syscall.LOCK_NB)
		if err == nil {
			return func() { _ = file.Close() }, nil
		}
		if !errors.Is(err, syscall.EWOULDBLOCK) {
			_ = file.Close()
			return nil, oops.Wrapf(err, "lock the pictures")
		}
		if waited == patience {
			fmt.Fprintln(os.Stderr, "Another demo is downloading the pictures. Waiting for it")
		}
		select {
		case <-ctx.Done():
			_ = file.Close()
			return nil, ctx.Err()
		case <-time.After(tick):
		}
	}
}

type noMetrics struct{}

func (noMetrics) ImageFailed()             {}
func (noMetrics) PackDrawn()               {}
func (noMetrics) TodoistStarted(time.Time) {}
func (noMetrics) TodoistSynced(time.Time)  {}
func (noMetrics) TodoistSyncFailed()       {}
