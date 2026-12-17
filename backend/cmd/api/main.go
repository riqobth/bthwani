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
	"net/url"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func rewriteLogoutBrowserResponse(r *http.Response) error {
	if r.Request == nil || r.Request.Method != http.MethodGet || r.Request.URL.Path != "/self-service/logout/browser" || r.StatusCode != http.StatusOK {
		return nil
	}
	raw, err := io.ReadAll(io.LimitReader(r.Body, 1<<20))
	if err != nil {
		return err
	}
	_ = r.Body.Close()
	var payload map[string]any
	if err := json.Unmarshal(raw, &payload); err == nil {
		if rawURL, ok := payload["logout_url"].(string); ok {
			if parsed, err := url.Parse(rawURL); err == nil && parsed.Path == "/self-service/logout" && parsed.RawQuery != "" {
				payload["logout_url"] = "/self-service/logout?" + parsed.RawQuery
				if encoded, err := json.Marshal(payload); err == nil {
					raw = encoded
				}
			}
		}
	}
	r.Body = io.NopCloser(bytes.NewReader(raw))
	r.ContentLength = int64(len(raw))
	r.Header.Set("Content-Length", strconv.Itoa(len(raw)))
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
	a := newAPI(db, config.identity.String(), &http.Client{Transport: transport, Timeout: 2 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }})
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
			return rewriteLogoutBrowserResponse(r)
		}}
	mux := http.NewServeMux()
	mux.Handle("/stores", productRoutes)
	mux.Handle("/stores/", productRoutes)
	mux.Handle("/orders", productRoutes)
	mux.Handle("/orders/", productRoutes)
	mux.Handle("/wallet", productRoutes)
	mux.Handle("/captain/availability", productRoutes)
	mux.Handle("/merchant/", productRoutes)
	mux.Handle("/operator/", productRoutes)
	mux.Handle("/me", productRoutes)
	mux.Handle("/me/", productRoutes)
	mux.Handle("/public/", productRoutes)
	browserProxy := func(w http.ResponseWriter, r *http.Request) {
		if len(r.Header.Values("X-Session-Token")) != 0 {
			httpapi.WriteError(w, 401)
			return
		}
		if r.Method == "POST" && (len(r.Header.Values("Origin")) != 1 ||
			!browserOriginAllowed(r.Header.Get("Origin"), local, config.browserOrigins)) {
			httpapi.WriteError(w, 403)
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
		if (r.Method == http.MethodPut || (r.Method == http.MethodPost && (r.URL.Path == "/stores" || strings.HasPrefix(r.URL.Path, "/stores/") || r.URL.Path == "/orders" || strings.HasPrefix(r.URL.Path, "/orders/") || r.URL.Path == "/wallet" || r.URL.Path == "/me" || strings.HasPrefix(r.URL.Path, "/me/") || strings.HasPrefix(r.URL.Path, "/merchant/") || strings.HasPrefix(r.URL.Path, "/operator/")))) && (len(r.Cookies()) > 0 || len(r.Header.Values("Origin")) > 0) {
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
	if err := serveUntilStopped(&srv, l, stop, 4*time.Second); err != nil {
		panic("serve")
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
