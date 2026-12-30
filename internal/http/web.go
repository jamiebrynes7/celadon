package http

import (
	"bytes"
	"compress/gzip"
	"io/fs"
	"mime"
	"net/http"
	"path"
	"strings"

	"github.com/samber/oops"
)

// Web is the built frontend, held in memory with its text files compressed.
type Web struct {
	files map[string]webFile // by URL path
}

type webFile struct {
	contentType string
	body, gzip  []byte
}

// LoadWeb reads the frontend that Vite built into dir.
func LoadWeb(dir fs.FS) (*Web, error) {
	web := &Web{files: map[string]webFile{}}
	err := fs.WalkDir(dir, ".", func(name string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() {
			return err
		}
		body, err := fs.ReadFile(dir, name)
		if err != nil {
			return err
		}
		file := webFile{contentType: contentType(name), body: body}
		if compressible(file.contentType) {
			if file.gzip, err = compress(body); err != nil {
				return err
			}
		}
		web.files["/"+name] = file
		return nil
	})
	if err != nil {
		return nil, oops.Wrapf(err, "read frontend")
	}

	index, ok := web.files["/index.html"]
	if !ok {
		return nil, oops.Errorf("the frontend has no index.html")
	}
	web.files["/"] = index
	return web, nil
}

// contentType doesn't ask the system for the types the frontend needs, since
// the container has no MIME database.
func contentType(name string) string {
	switch path.Ext(name) {
	case ".js":
		return "text/javascript; charset=utf-8"
	case ".webmanifest":
		return "application/manifest+json"
	case ".webp":
		return "image/webp"
	case ".svg":
		return "image/svg+xml"
	case ".png":
		return "image/png"
	case ".ico":
		return "image/x-icon"
	}
	if t := mime.TypeByExtension(path.Ext(name)); t != "" {
		return t
	}
	return "application/octet-stream"
}

// compressible is false for images other than SVG, which are compressed already.
func compressible(contentType string) bool {
	return !strings.HasPrefix(contentType, "image/") || contentType == "image/svg+xml"
}

func compress(body []byte) ([]byte, error) {
	var b bytes.Buffer
	z, err := gzip.NewWriterLevel(&b, gzip.BestCompression)
	if err != nil {
		return nil, err
	}
	if _, err := z.Write(body); err != nil {
		return nil, err
	}
	if err := z.Close(); err != nil {
		return nil, err
	}
	return b.Bytes(), nil
}

func (web *Web) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	file, ok := web.files[r.URL.Path]
	if !ok {
		http.NotFound(w, r)
		return
	}

	h := w.Header()
	h.Set("Content-Type", file.contentType)
	if strings.HasPrefix(r.URL.Path, "/assets/") {
		// Vite puts a hash of the content in these names.
		h.Set("Cache-Control", "public, max-age=31536000, immutable")
	} else {
		h.Set("Cache-Control", "no-cache")
	}

	body := file.body
	if file.gzip != nil {
		h.Set("Vary", "Accept-Encoding")
		if strings.Contains(r.Header.Get("Accept-Encoding"), "gzip") {
			h.Set("Content-Encoding", "gzip")
			body = file.gzip
		}
	}
	_, _ = w.Write(body)
}
