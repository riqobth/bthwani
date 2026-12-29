// Package web mounts the Customer Web export and its public Store pages.
package web

import (
	"errors"
	"io/fs"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/web/customerstore"
)

// RegisterCustomer serves only the exported asset directories and the app shell.
func RegisterCustomer(mux *http.ServeMux, assets fs.FS, origin string, read customerstore.Reader) error {
	index, err := fs.Stat(assets, "index.html")
	if err != nil || !index.Mode().IsRegular() {
		return errors.New("customer web export index missing")
	}
	if origin != "" {
		page, err := customerstore.New(assets, origin, read)
		if err != nil {
			return err
		}
		mux.Handle("GET /store/{id}", page)
	}
	serveFile := func(w http.ResponseWriter, r *http.Request, name string) {
		if !fs.ValidPath(name) {
			http.NotFound(w, r)
			return
		}
		st, err := fs.Stat(assets, name)
		if err != nil || !st.Mode().IsRegular() {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Referrer-Policy", "no-referrer")
		http.ServeFileFS(w, r, assets, name)
	}
	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) { serveFile(w, r, "index.html") })
	mux.HandleFunc("GET /_expo/{asset...}", func(w http.ResponseWriter, r *http.Request) { serveFile(w, r, "_expo/"+r.PathValue("asset")) })
	mux.HandleFunc("GET /assets/{asset...}", func(w http.ResponseWriter, r *http.Request) { serveFile(w, r, "assets/"+r.PathValue("asset")) })
	return nil
}
