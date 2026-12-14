package main

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/catalog/queries"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/queries"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/queries"
	fulfillmentqueries "github.com/riqobth/bthwani/backend/internal/modules/fulfillment/queries"
	identityqueries "github.com/riqobth/bthwani/backend/internal/modules/identity/queries"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"io/fs"
	"net"
	"net/http"
	"net/http/httputil"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"
)

type api struct {
	db                 *pgxpool.Pool
	merchantsQueries   *merchantsqueries.Queries
	identityQueries    *identityqueries.Queries
	catalogQueries     *catalogqueries.Queries
	commerceQueries    *commercequeries.Queries
	financeQueries     *financequeries.Queries
	fulfillmentQueries *fulfillmentqueries.Queries
	identityURL        string
	client             *http.Client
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
	codes := map[int]httpapi.ErrorCode{400: "invalid_input", 401: "unauthorized", 403: "forbidden", 404: "not_found", 409: "conflict", 503: "unavailable"}
	respond(w, status, httpapi.Error{Code: codes[status]})
}
func (a api) subject(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	tokens := r.Header.Values("X-Session-Token")
	cookies := r.CookiesNamed("ory_kratos_session")
	validNative := len(tokens) == 1 && len(cookies) == 0 && len(tokens[0]) > 0 && len(tokens[0]) <= 4096 && !strings.ContainsAny(tokens[0], ", \t")
	validBrowser := len(tokens) == 0 && len(cookies) == 1 && len(cookies[0].Value) > 0 && len(cookies[0].Value) <= 8192
	if !validNative && !validBrowser {
		reject(w, 401)
		return uuid.Nil, false
	}
	ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, "GET", a.identityURL+"/sessions/whoami", nil)
	if err != nil {
		reject(w, 503)
		return uuid.Nil, false
	}
	if validNative {
		req.Header.Set("X-Session-Token", tokens[0])
	} else {
		req.AddCookie(cookies[0])
	}
	res, err := a.client.Do(req)
	if err != nil {
		reject(w, 503)
		return uuid.Nil, false
	}
	defer res.Body.Close()
	if res.StatusCode == 401 || res.StatusCode == 403 {
		reject(w, 401)
		return uuid.Nil, false
	}
	if res.StatusCode != 200 {
		reject(w, 503)
		return uuid.Nil, false
	}
	var s session
	if json.NewDecoder(http.MaxBytesReader(w, res.Body, 1<<20)).Decode(&s) != nil {
		reject(w, 503)
		return uuid.Nil, false
	}
	id, err := uuid.Parse(s.Identity.ID)
	if err != nil || id == uuid.Nil || !s.Active || s.Identity.State != "active" || !s.ExpiresAt.After(time.Now()) {
		reject(w, 401)
		return uuid.Nil, false
	}
	// Scope the client’s in-memory retry to this validated identity. This
	// value is never used to establish identity or grant permissions.
	scope := fmt.Sprintf("%x", sha256.Sum256([]byte("merchant-draft:"+id.String())))
	if expected := r.Header.Values("X-Merchant-Context"); len(expected) > 0 && (len(expected) != 1 || expected[0] != scope) {
		reject(w, 403)
		return uuid.Nil, false
	}
	if r.Method == http.MethodGet && (r.URL.Path == "/stores" || r.URL.Path == "/me") {
		w.Header().Set("X-Merchant-Context", scope)
	}
	return id, true
}
func (a api) actor(w http.ResponseWriter, r *http.Request) (int64, bool) {
	id, ok := a.subject(w, r)
	if !ok {
		return 0, false
	}
	return a.linkedPerson(w, r, id)
}
func (a api) linkedPerson(w http.ResponseWriter, r *http.Request, id uuid.UUID) (int64, bool) {
	var person int64
	err := a.db.QueryRow(r.Context(), "SELECT person_id FROM scope_probe.identity_links WHERE provider_subject=$1", id.String()).Scan(&person)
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
	rows, err := a.merchantsQueries.ListAccessibleStores(r.Context(), person)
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
	v, err := a.merchantsQueries.GetAccessibleStore(r.Context(), merchantsqueries.GetAccessibleStoreParams{PersonID: person, ID: id})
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
	config, err := loadLocalConfig(os.Getenv)
	if err != nil {
		panic(err)
	}
	db, err := pgxpool.NewWithConfig(ctx, config.db)
	if err != nil {
		panic("db config")
	}
	defer db.Close()
	if db.Ping(ctx) != nil {
		panic("db ping")
	}
	// The local identity service must not inherit an external proxy.
	transport := http.DefaultTransport.(*http.Transport).Clone()
	transport.Proxy = nil
	defer transport.CloseIdleConnections()
	a := api{db: db, merchantsQueries: merchantsqueries.New(db), identityQueries: identityqueries.New(db), catalogQueries: catalogqueries.New(db), commerceQueries: commercequeries.New(db), financeQueries: financequeries.New(db), fulfillmentQueries: fulfillmentqueries.New(db), identityURL: config.identity.String(), client: &http.Client{Transport: transport, Timeout: 2 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}}
	stores := httpapi.HandlerWithOptions(a, httpapi.StdHTTPServerOptions{ErrorHandlerFunc: func(w http.ResponseWriter, r *http.Request, err error) { reject(w, 400) }})
	l, err := net.Listen("tcp4", config.listen)
	if err != nil {
		panic("listen")
	}
	defer l.Close()
	local := "http://" + l.Addr().String()
	origin := local
	if config.browserOrigin != "" {
		origin = config.browserOrigin
	}
	target := config.identity
	proxy := &httputil.ReverseProxy{Transport: transport, Rewrite: func(r *httputil.ProxyRequest) {
		r.SetURL(target)
		r.SetXForwarded()
	}, ErrorHandler: func(w http.ResponseWriter, r *http.Request, err error) { reject(w, 503) },
		ModifyResponse: func(r *http.Response) error { r.Header.Set("Cache-Control", "no-store"); return nil }}
	mux := http.NewServeMux()
	mux.Handle("/stores", stores)
	mux.Handle("/stores/", stores)
	mux.Handle("/orders", stores)
	mux.Handle("/orders/", stores)
	mux.Handle("/wallet", stores)
	mux.Handle("/captain/availability", stores)
	mux.Handle("/merchant/", stores)
	mux.Handle("/operator/", stores)
	mux.Handle("/me", stores)
	mux.Handle("/me/", stores)
	mux.Handle("/public/", stores)
	browserProxy := func(w http.ResponseWriter, r *http.Request) {
		if len(r.Header.Values("X-Session-Token")) != 0 {
			reject(w, 401)
			return
		}
		if r.Method == "POST" && (len(r.Header.Values("Origin")) != 1 || r.Header.Get("Origin") != origin) {
			reject(w, 403)
			return
		}
		proxy.ServeHTTP(w, r)
	}
	mux.HandleFunc("GET /self-service/login/browser", browserProxy)
	mux.HandleFunc("POST /self-service/login", browserProxy)
	mux.HandleFunc("GET /self-service/registration/browser", browserProxy)
	mux.HandleFunc("POST /self-service/registration", browserProxy)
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

	fmt.Println(local)
	srv := http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Host != l.Addr().String() {
			reject(w, 403)
			return
		}
		if (r.Method == http.MethodPut || (r.Method == http.MethodPost && (r.URL.Path == "/stores" || strings.HasPrefix(r.URL.Path, "/stores/") || r.URL.Path == "/orders" || strings.HasPrefix(r.URL.Path, "/orders/") || r.URL.Path == "/wallet" || r.URL.Path == "/me" || strings.HasPrefix(r.URL.Path, "/me/") || strings.HasPrefix(r.URL.Path, "/merchant/") || strings.HasPrefix(r.URL.Path, "/operator/")))) && (len(r.Cookies()) > 0 || len(r.Header.Values("Origin")) > 0) {
			if len(r.Header.Values("Origin")) != 1 || r.Header.Get("Origin") != origin {
				reject(w, 403)
				return
			}
		}
		ctx, cancel := context.WithTimeout(r.Context(), 6*time.Second)
		defer cancel()
		mux.ServeHTTP(w, r.WithContext(ctx))
	}), ReadHeaderTimeout: 3 * time.Second, ReadTimeout: 6 * time.Second, WriteTimeout: 8 * time.Second, IdleTimeout: 30 * time.Second, MaxHeaderBytes: 32768}
	stop, release := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer release()
	done := make(chan struct{})
	go func() {
		defer close(done)
		<-stop.Done()
		drain, cancel := context.WithTimeout(context.Background(), 4*time.Second)
		defer cancel()
		if srv.Shutdown(drain) != nil {
			_ = srv.Close()
		}
	}()
	if err := srv.Serve(l); !errors.Is(err, http.ErrServerClosed) {
		panic("serve")
	}
	<-done
}
