// The demo is the game at localhost in a prepared situation, to try and to take
// pictures of. It reads no settings from the environment, so those of a
// developer can't lead it to real data. It isn't in the image.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"log/slog"
	"net"
	nethttp "net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"
	_ "time/tzdata" // Europe/London without relying on the system's zoneinfo

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
	"github.com/jamiebrynes7/celadon/internal/http"
)

// usualPort is where the demo is unless that is taken, as by another one.
const usualPort = 8090

type options struct {
	webDir string
	// port is 0 for the usual one, or any that is free.
	port      int
	situation string
	// stopsWithInput ends the demo along with the program that started it, even if
	// that is killed.
	stopsWithInput bool
	needsPictures  bool
}

func main() {
	var o options
	flag.StringVar(&o.webDir, "web", "web/dist", "the folder with the built frontend")
	flag.IntVar(&o.port, "port", 0, fmt.Sprintf("the port, which is %d or any free one if this isn't given", usualPort))
	flag.BoolVar(&o.stopsWithInput, "stop-with-input", false, "stop once the standard input ends")
	flag.BoolVar(&o.needsPictures, "need-pictures", false, "fail if a card's picture can't be downloaded, rather than do without it")
	flag.Usage = func() {
		_, _ = fmt.Fprintf(flag.CommandLine.Output(), "usage: demo [flags] [situation]\n\nThe situations are %s.\n\n", strings.Join(situationNames(), ", "))
		flag.PrintDefaults()
	}
	flag.Parse()
	if o.situation = flag.Arg(0); o.situation == "" {
		o.situation = situations[0].name
	}
	if _, ok := findSituation(o.situation); !ok || flag.NArg() > 1 {
		flag.Usage()
		os.Exit(2)
	}
	slog.SetDefault(slog.New(slog.NewTextHandler(os.Stderr, &slog.HandlerOptions{Level: slog.LevelWarn})))

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()
	if o.stopsWithInput {
		go func() {
			_, _ = io.Copy(io.Discard, os.Stdin)
			stop()
		}()
	}
	if err := run(ctx, o); err != nil && ctx.Err() == nil {
		fmt.Fprintf(os.Stderr, "error: %v\n", err)
		os.Exit(1)
	}
}

func run(ctx context.Context, o options) (err error) {
	sets, err := catalogue.Sets()
	if err != nil {
		return oops.Wrapf(err, "load the sets")
	}
	web, err := http.LoadWeb(os.DirFS(o.webDir))
	if err != nil {
		return oops.Wrapf(err, "load the frontend from %s", o.webDir)
	}
	cache, err := os.UserCacheDir()
	if err != nil {
		return oops.Wrapf(err, "find the cache folder")
	}
	pictures, err := openPictures(ctx, filepath.Join(cache, "celadon-demo", "images"), catalogue.Originals(sets), o.needsPictures)
	if err != nil {
		return err
	}

	dir, err := os.MkdirTemp("", "celadon-demo-")
	if err != nil {
		return oops.Wrapf(err, "make a folder for the databases")
	}
	defer func() { err = errors.Join(err, os.RemoveAll(dir)) }()
	d := newDemo(dir, sets, web, pictures)
	defer func() { err = errors.Join(err, d.close()) }()
	if err := d.start(ctx, o.situation); err != nil {
		return err
	}

	listener, err := listen(o.port)
	if err != nil {
		return err
	}
	// Not localhost, which may lead to another program that has the port on IPv6.
	address := fmt.Sprintf("http://%s", listener.Addr())
	// web/shots looks for the first address in this.
	fmt.Printf("Celadon's demo is at %s in the situation %q.\nTo start over, or for another situation: %s%s\n", address, o.situation, address, demoPath)
	return serve(ctx, listener, d)
}

// listen only ever listens on this computer.
func listen(port int) (net.Listener, error) {
	on := func(port int) (net.Listener, error) {
		return net.Listen("tcp", net.JoinHostPort("127.0.0.1", strconv.Itoa(port)))
	}
	if port != 0 {
		listener, err := on(port)
		return listener, oops.Wrapf(err, "listen on port %d", port)
	}
	listener, err := on(usualPort)
	if errors.Is(err, syscall.EADDRINUSE) {
		listener, err = on(0)
	}
	return listener, oops.Wrapf(err, "listen")
}

func serve(ctx context.Context, listener net.Listener, handler nethttp.Handler) error {
	server := &nethttp.Server{Handler: handler, ReadHeaderTimeout: 10 * time.Second}
	failed := make(chan error, 1)
	go func() { failed <- server.Serve(listener) }()
	select {
	case err := <-failed:
		return oops.Wrapf(err, "serve")
	case <-ctx.Done():
	}
	// Nothing is lost if a request doesn't end in time.
	patience, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	if err := server.Shutdown(patience); err != nil {
		return oops.Wrapf(server.Close(), "stop the server")
	}
	return nil
}
