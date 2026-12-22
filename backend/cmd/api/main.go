package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"net"
	"net/http"
	"net/http/httputil"
	"os"
	"os/signal"
	"regexp"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/notifications"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var sessionID = regexp.MustCompile(`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$`)

type sessionIdentity struct {
	ID string `json:"id"`
}
type browserSession struct {
	ID              string          `json:"id"`
	Identity        sessionIdentity `json:"identity"`
	AuthenticatedAt string          `json:"authenticated_at,omitempty"`
	ExpiresAt       string          `json:"expires_at,omitempty"`
}

// Limit browser session responses to the fields required by account security.
func minimizeSessionResponse(r *http.Response) error {
	if r.StatusCode != http.StatusOK || r.Request.Method != http.MethodGet ||
		(r.Request.URL.Path != "/sessions" && r.Request.URL.Path != "/sessions/whoami") {
		return nil
	}
	defer r.Body.Close()
	raw, err := io.ReadAll(io.LimitReader(r.Body, 1<<20+1))
	if err != nil || len(raw) > 1<<20 {
		return errors.New("invalid session response")
	}
	var value any
	if r.Request.URL.Path == "/sessions" {
		var rows []browserSession
		if err = json.Unmarshal(raw, &rows); err != nil || len(rows) > 100 {
			return errors.New("invalid session list")
		}
		value = rows
	} else {
		var row browserSession
		if err = json.Unmarshal(raw, &row); err != nil {
			return errors.New("invalid session")
		}
		value = struct {
			ID       string          `json:"id"`
			Identity sessionIdentity `json:"identity"`
		}{row.ID, row.Identity}
	}
	body, err := json.Marshal(value)
	if err != nil {
		return err
	}
	r.Body = io.NopCloser(bytes.NewReader(body))
	r.ContentLength = int64(len(body))
	r.Header.Set("Content-Length", strconv.Itoa(len(body)))
	r.Header.Set("Content-Type", "application/json")
	r.Header.Del("ETag")
	r.Header.Del("Link")
	return nil
}

func browserOriginAllowed(value, local string, origins []string) bool {
	if len(origins) == 0 {
		return value == local
	}
	for _, origin := range origins {
		if value == origin {
			return true
		}
	}
	return false
}

func main() {
	// Startup has a deadline; the server lifetime must not inherit that deadline.
	lifetime := context.Background()
	ctx, cancel := context.WithTimeout(lifetime, 10*time.Second)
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
	localClient := &http.Client{Transport: transport, Timeout: 2 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	a := newAPI(db, config.identity.String(), localClient)
	if config.paymentProvider != nil {
		a.Finance.ConfigureSyntheticPaymentProvider(config.paymentProvider.String(), config.paymentToken, localClient)
		a.Finance.ConfigureSyntheticPayoutToken(config.payoutToken)
	}
	productRoutes := httpapi.HandlerWithOptions(a, httpapi.StdHTTPServerOptions{ErrorHandlerFunc: func(w http.ResponseWriter, r *http.Request, err error) { httpapi.WriteError(w, 400) }})
	l, err := net.Listen("tcp4", config.listen)
	if err != nil {
		panic("listen")
	}
	defer l.Close()
	local := "http://" + l.Addr().String()
	target := config.identity
	proxy := &httputil.ReverseProxy{Transport: transport, Rewrite: func(r *httputil.ProxyRequest) {
		r.SetURL(target)
		r.SetXForwarded()
	}, ErrorHandler: func(w http.ResponseWriter, r *http.Request, err error) { httpapi.WriteError(w, 503) },
		ModifyResponse: func(r *http.Response) error {
			r.Header.Set("Cache-Control", "no-store")
			return minimizeSessionResponse(r)
		}}
	mux := http.NewServeMux()
	mux.Handle("/appearance/", productRoutes)
	mux.Handle("/stores", productRoutes)
	mux.Handle("/stores/", productRoutes)
	mux.Handle("/orders", productRoutes)
	mux.Handle("/orders/", productRoutes)
	mux.Handle("/delivery-locations/", productRoutes)
	mux.Handle("/content/", productRoutes)
	mux.Handle("/logistics/", productRoutes)
	mux.Handle("/mobility/", productRoutes)
	mux.Handle("/wallet", productRoutes)
	mux.Handle("/captain/", productRoutes)
	mux.Handle("/merchant/", productRoutes)
	mux.Handle("/operator/", productRoutes)
	scopedIdentityMutation := func(w http.ResponseWriter, r *http.Request) {
		if len(r.Header.Values("X-Session-Token")) == 0 &&
			(len(r.Header.Values("Origin")) != 1 || !browserOriginAllowed(r.Header.Get("Origin"), local, config.browserOrigins)) {
			httpapi.WriteError(w, 403)
			return
		}
		productRoutes.ServeHTTP(w, r)
	}
	mux.HandleFunc("POST /me/sessions/revoke-others", scopedIdentityMutation)
	mux.HandleFunc("DELETE /me/sessions/{id}", scopedIdentityMutation)
	mux.HandleFunc("POST /me/logout", scopedIdentityMutation)
	mux.Handle("/me", productRoutes)
	mux.Handle("/me/", productRoutes)
	mux.Handle("/public/", productRoutes)
	browserProxy := func(w http.ResponseWriter, r *http.Request) {
		if len(r.Header.Values("X-Session-Token")) != 0 {
			httpapi.WriteError(w, 401)
			return
		}
		if r.Method != "GET" && (len(r.Header.Values("Origin")) != 1 ||
			!browserOriginAllowed(r.Header.Get("Origin"), local, config.browserOrigins)) {
			httpapi.WriteError(w, 403)
			return
		}
		proxy.ServeHTTP(w, r)
	}
	mux.HandleFunc("GET /sessions", browserProxy)
	mux.HandleFunc("GET /sessions/whoami", browserProxy)
	mux.HandleFunc("DELETE /sessions", browserProxy)
	mux.HandleFunc("DELETE /sessions/{id}", func(w http.ResponseWriter, r *http.Request) {
		if !sessionID.MatchString(r.PathValue("id")) {
			httpapi.WriteError(w, 400)
			return
		}
		browserProxy(w, r)
	})
	mux.HandleFunc("GET /self-service/login/browser", browserProxy)
	mux.HandleFunc("POST /self-service/login", browserProxy)
	mux.HandleFunc("GET /self-service/registration/browser", browserProxy)
	mux.HandleFunc("POST /self-service/registration", browserProxy)
	mux.HandleFunc("GET /self-service/settings/browser", browserProxy)
	mux.HandleFunc("GET /self-service/settings/flows", browserProxy)
	mux.HandleFunc("POST /self-service/settings", browserProxy)
	mux.HandleFunc("GET /self-service/recovery/browser", browserProxy)
	mux.HandleFunc("GET /self-service/recovery/flows", browserProxy)
	mux.HandleFunc("POST /self-service/recovery", browserProxy)
	mux.HandleFunc("GET /self-service/logout/browser", browserProxy)
	mux.HandleFunc("GET /self-service/logout", browserProxy)
	if webRoot := os.Getenv("BTHWANI_API_WEB_ROOT"); webRoot != "" {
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
			httpapi.WriteError(w, 403)
			return
		}
		if (r.Method == http.MethodPut || (r.Method == http.MethodDelete && strings.HasPrefix(r.URL.Path, "/delivery-locations/")) || (r.Method == http.MethodPost && (strings.HasPrefix(r.URL.Path, "/delivery-locations/") || r.URL.Path == "/stores" || strings.HasPrefix(r.URL.Path, "/stores/") || r.URL.Path == "/orders" || strings.HasPrefix(r.URL.Path, "/orders/") || r.URL.Path == "/wallet" || r.URL.Path == "/me" || strings.HasPrefix(r.URL.Path, "/me/") || strings.HasPrefix(r.URL.Path, "/merchant/") || strings.HasPrefix(r.URL.Path, "/operator/")))) && (len(r.Cookies()) > 0 || len(r.Header.Values("Origin")) > 0) {
			if len(r.Header.Values("Origin")) != 1 ||
				!browserOriginAllowed(r.Header.Get("Origin"), local, config.browserOrigins) {
				httpapi.WriteError(w, 403)
				return
			}
		}
		ctx, cancel := context.WithTimeout(r.Context(), 6*time.Second)
		defer cancel()
		mux.ServeHTTP(w, r.WithContext(ctx))
	}), ReadHeaderTimeout: 3 * time.Second, ReadTimeout: 6 * time.Second, WriteTimeout: 8 * time.Second, IdleTimeout: 30 * time.Second, MaxHeaderBytes: 32768}
	stop, release := signal.NotifyContext(lifetime, os.Interrupt, syscall.SIGTERM)
	defer release()
	var pushDone chan struct{}
	if project := os.Getenv("BTHWANI_FCM_PROJECT_ID"); project != "" {
		sender, err := notifications.NewFCM(stop, project)
		if err != nil {
			panic("FCM configuration")
		}
		pushDone = make(chan struct{})
		go func() { defer close(pushDone); a.Notifications.Run(stop, sender) }()
	}
	if err := serveUntilStopped(&srv, l, stop, 4*time.Second); err != nil {
		panic("serve")
	}
	if pushDone != nil {
		release()
		<-pushDone
	}
}

// Stop accepting work on cancellation, but give in-flight requests their own
// bounded drain interval. Also join the shutdown path if Serve fails early.
func serveUntilStopped(srv *http.Server, l net.Listener, stop context.Context, timeout time.Duration) error {
	running, cancel := context.WithCancel(stop)
	defer cancel()
	done := make(chan struct{})
	go func() {
		defer close(done)
		<-running.Done()
		drain, release := context.WithTimeout(context.WithoutCancel(running), timeout)
		defer release()
		if srv.Shutdown(drain) != nil {
			_ = srv.Close()
		}
	}()
	err := srv.Serve(l)
	cancel()
	<-done
	if errors.Is(err, http.ErrServerClosed) {
		return nil
	}
	return err
}
