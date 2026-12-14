package main

import (
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/queries"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"io/fs"
	"net"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"strings"
	"time"
)

type api struct {
	db          *pgxpool.Pool
	q           *queries.Queries
	identityURL string
	client      *http.Client
}
type session struct {
	Active    bool      `json:"active"`
	ExpiresAt time.Time `json:"expires_at"`
	Identity  struct {
		ID    string `json:"id"`
		State string `json:"state"`
	} `json:"identity"`
}

func respond(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}
func reject(w http.ResponseWriter, status int) {
	codes := map[int]httpapi.ErrorCode{400: "invalid_input", 401: "unauthorized", 403: "forbidden", 404: "not_found", 503: "unavailable"}
	respond(w, status, httpapi.Error{Code: codes[status]})
}
func (a api) actor(w http.ResponseWriter, r *http.Request) (int64, bool) {
	tokens := r.Header.Values("X-Session-Token")
	cookies := r.CookiesNamed("ory_kratos_session")
	validNative := len(tokens) == 1 && len(cookies) == 0 && len(tokens[0]) > 0 && len(tokens[0]) <= 4096 && !strings.ContainsAny(tokens[0], ", \t")
	validBrowser := len(tokens) == 0 && len(cookies) == 1 && len(cookies[0].Value) > 0 && len(cookies[0].Value) <= 8192
	if !validNative && !validBrowser {
		reject(w, 401)
		return 0, false
	}
	ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, "GET", a.identityURL+"/sessions/whoami", nil)
	if err != nil {
		reject(w, 503)
		return 0, false
	}
	if validNative {
		req.Header.Set("X-Session-Token", tokens[0])
	} else {
		req.AddCookie(cookies[0])
	}
	res, err := a.client.Do(req)
	if err != nil {
		reject(w, 503)
		return 0, false
	}
	defer res.Body.Close()
	if res.StatusCode == 401 || res.StatusCode == 403 {
		reject(w, 401)
		return 0, false
	}
	if res.StatusCode != 200 {
		reject(w, 503)
		return 0, false
	}
	var s session
	if json.NewDecoder(http.MaxBytesReader(w, res.Body, 1<<20)).Decode(&s) != nil {
		reject(w, 503)
		return 0, false
	}
	id, err := uuid.Parse(s.Identity.ID)
	if err != nil || id == uuid.Nil || !s.Active || s.Identity.State != "active" || !s.ExpiresAt.After(time.Now()) {
		reject(w, 401)
		return 0, false
	}
	var person int64
	err = a.db.QueryRow(r.Context(), "SELECT person_id FROM scope_probe.identity_links WHERE provider_subject=$1", id.String()).Scan(&person)
	if errors.Is(err, pgx.ErrNoRows) {
		reject(w, 403)
		return 0, false
	}
	if err != nil {
		reject(w, 503)
		return 0, false
	}
	return person, true
}

func (a api) ListStores(w http.ResponseWriter, r *http.Request) {
	person, ok := a.actor(w, r)
	if !ok {
		return
	}
	rows, err := a.q.ListAccessibleStores(r.Context(), person)
	if err != nil {
		reject(w, 503)
		return
	}
	out := make([]httpapi.Store, 0, len(rows))
	for _, v := range rows {
		out = append(out, httpapi.Store{Id: v.ID, Name: v.Name})
	}
	respond(w, 200, out)
}
func (a api) GetStore(w http.ResponseWriter, r *http.Request, id int64) {
	person, ok := a.actor(w, r)
	if !ok {
		return
	}
	if id < 1 || id > 9007199254740991 {
		reject(w, 400)
		return
	}
	v, err := a.q.GetAccessibleStore(r.Context(), queries.GetAccessibleStoreParams{PersonID: person, ID: id})
	if errors.Is(err, pgx.ErrNoRows) {
		reject(w, 404)
		return
	}
	if err != nil {
		reject(w, 503)
		return
	}
	respond(w, 200, httpapi.Store{Id: v.ID, Name: v.Name})
}
func main() {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	dsn, base := os.Getenv("PROBE_RUNTIME_DSN"), os.Getenv("PROBE_IDENTITY_URL")
	if dsn == "" || base == "" {
		panic("explicit synthetic configuration required")
	}
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		panic("db config")
	}
	defer db.Close()
	if db.Ping(ctx) != nil {
		panic("db ping")
	}
	a := api{db, queries.New(db), base, &http.Client{Timeout: 2 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}}
	stores := httpapi.HandlerWithOptions(a, httpapi.StdHTTPServerOptions{ErrorHandlerFunc: func(w http.ResponseWriter, r *http.Request, err error) { reject(w, 400) }})
	listen := os.Getenv("PROBE_LISTEN")
	if listen == "" {
		listen = "127.0.0.1:0"
	}
	host, _, err := net.SplitHostPort(listen)
	if err != nil || host != "127.0.0.1" {
		panic("loopback only")
	}
	l, err := net.Listen("tcp4", listen)
	if err != nil {
		panic("listen")
	}
	origin := "http://" + l.Addr().String()
	target, err := url.Parse(base)
	if err != nil || target.Scheme != "http" || target.Hostname() != "127.0.0.1" {
		panic("loopback provider required")
	}
	proxy := &httputil.ReverseProxy{Rewrite: func(r *httputil.ProxyRequest) {
		r.SetURL(target)
		r.SetXForwarded()
	}, ErrorHandler: func(w http.ResponseWriter, r *http.Request, err error) { reject(w, 503) },
		ModifyResponse: func(r *http.Response) error { r.Header.Set("Cache-Control", "no-store"); return nil }}
	mux := http.NewServeMux()
	mux.Handle("/stores", stores)
	mux.Handle("/stores/", stores)
	browserProxy := func(w http.ResponseWriter, r *http.Request) {
		if len(r.Header.Values("X-Session-Token")) != 0 {
			reject(w, 401)
			return
		}
		if r.Method == "POST" && r.Header.Get("Origin") != origin {
			reject(w, 403)
			return
		}
		proxy.ServeHTTP(w, r)
	}
	mux.HandleFunc("GET /self-service/login/browser", browserProxy)
	mux.HandleFunc("POST /self-service/login", browserProxy)
	mux.HandleFunc("GET /self-service/logout/browser", browserProxy)
	mux.HandleFunc("GET /self-service/logout", browserProxy)
	if webRoot := os.Getenv("PROBE_WEB_ROOT"); webRoot != "" {
		root, err := os.OpenRoot(webRoot)
		if err != nil {
			panic("invalid web export root")
		}
		defer root.Close()
		assets := root.FS()
		index, err := fs.Stat(assets, "index.html")
		if err != nil || !index.Mode().IsRegular() {
			panic("web export index missing")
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
			http.ServeFileFS(w, r, assets, name)
		}
		mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) { serveFile(w, r, "index.html") })
		mux.HandleFunc("GET /_expo/{asset...}", func(w http.ResponseWriter, r *http.Request) { serveFile(w, r, "_expo/"+r.PathValue("asset")) })
		mux.HandleFunc("GET /assets/{asset...}", func(w http.ResponseWriter, r *http.Request) { serveFile(w, r, "assets/"+r.PathValue("asset")) })
	}

	fmt.Println("http://" + l.Addr().String())
	srv := http.Server{Handler: mux, ReadHeaderTimeout: 3 * time.Second, WriteTimeout: 8 * time.Second}
	if srv.Serve(l) != nil {
		panic("serve")
	}
}
