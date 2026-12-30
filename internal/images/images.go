// Package images downloads the originals of Celadon's images, converts them to
// WebP and serves the results. The folder it fills can be deleted: whatever is
// missing at the next start is downloaded again.
package images

import (
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"fmt"
	"io/fs"
	"log/slog"
	"net/http"
	"os"
	"path/filepath"
	"sync"

	"github.com/samber/oops"
)

// Original is an image somewhere on the internet, and what to make from it.
type Original struct {
	URL      string
	Versions []Version
	// MinSide is the fewest pixels its shorter side may have, for one that is
	// smaller than the pictures of cards and packs.
	MinSide int
}

// Version is one WebP made from an original.
type Version struct {
	// Name is unique among all images, and safe in a file name and a URL.
	Name string
	// Crop is cut out before resizing. Nil takes the whole original.
	Crop *Crop
	// Width and Height may both be 0, which keeps the original's size.
	Width, Height int
	Quality       int
}

type Crop struct{ X, Y, Width, Height int }

// fileName has a hash of how the file is made, so that changing that makes the
// image anew.
func (v Version) fileName(url string) string {
	recipe := fmt.Sprintf("%s %dx%d q%d", url, v.Width, v.Height, v.Quality)
	if v.Crop != nil {
		recipe += fmt.Sprintf(" crop %+v", *v.Crop)
	}
	return v.Name + "." + shortHash([]byte(recipe)) + ".webp"
}

func shortHash(data []byte) string {
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:6])
}

// ContentName is a file name for the image that changes when its content does,
// so that browsers can keep it for good.
func ContentName(name string, content []byte) string {
	return name + "." + shortHash(content) + ".webp"
}

// IsWebP reports whether data is a WebP that hasn't been cut short.
func IsWebP(data []byte) bool {
	return len(data) > 12 &&
		bytes.Equal(data[:4], []byte("RIFF")) && bytes.Equal(data[8:12], []byte("WEBP")) &&
		int64(binary.LittleEndian.Uint32(data[4:8]))+8 == int64(len(data))
}

// Store is the folder of converted images.
type Store struct {
	dir       string
	originals []Original
	total     int

	mu sync.RWMutex
	// served maps an image's name to its current ContentName, and files that
	// to its path.
	served, files map[string]string
}

// Open prepares the folder and finds the images that are already in it.
func Open(dir string, originals []Original) (*Store, error) {
	s := &Store{dir: dir, originals: originals, served: map[string]string{}, files: map[string]string{}}

	// Whatever an interrupted run left behind.
	if err := os.RemoveAll(s.workDir()); err != nil {
		return nil, oops.Wrapf(err, "clear work folder")
	}
	if err := os.MkdirAll(s.workDir(), 0o755); err != nil {
		return nil, oops.Wrapf(err, "create image folder")
	}

	for _, o := range originals {
		for _, v := range o.Versions {
			s.total++
			if err := s.add(v.Name, filepath.Join(dir, v.fileName(o.URL))); err != nil && !errors.Is(err, fs.ErrNotExist) {
				slog.Warn("Ignoring stored image", "image", v.Name, "error", err)
			}
		}
	}
	return s, nil
}

// workDir is inside the folder, so that files can be renamed out of it.
func (s *Store) workDir() string { return filepath.Join(s.dir, "work") }

func (s *Store) add(name, path string) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	if !IsWebP(data) {
		return oops.Errorf("%s isn't a complete WebP", filepath.Base(path))
	}

	s.mu.Lock()
	defer s.mu.Unlock()
	served := ContentName(name, data)
	s.served[name] = served
	s.files[served] = path
	return nil
}

// Served returns the file name an image is served under, or "" while it is
// missing.
func (s *Store) Served(name string) string {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.served[name]
}

// Counts returns how many images there are and how many are still missing.
func (s *Store) Counts() (ready, missing int) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return len(s.served), s.total - len(s.served)
}

func (s *Store) missing() []Original {
	var missing []Original
	for _, o := range s.originals {
		for _, v := range o.Versions {
			if s.Served(v.Name) == "" {
				missing = append(missing, o)
				break
			}
		}
	}
	return missing
}

// ServeFile answers with the image that has this file name.
func (s *Store) ServeFile(w http.ResponseWriter, r *http.Request, file string) {
	s.mu.RLock()
	path, ok := s.files[file]
	s.mu.RUnlock()
	if !ok {
		http.NotFound(w, r)
		return
	}
	data, err := os.ReadFile(path)
	if err != nil {
		slog.ErrorContext(r.Context(), "Read image", "file", file, "error", err)
		http.Error(w, "Internal server error", http.StatusInternalServerError)
		return
	}
	ServeWebP(w, data)
}

// ServeWebP sends an image whose URL holds its ContentName.
func ServeWebP(w http.ResponseWriter, data []byte) {
	w.Header().Set("Content-Type", "image/webp")
	w.Header().Set("Cache-Control", "public, max-age=31536000, immutable")
	_, _ = w.Write(data)
}
