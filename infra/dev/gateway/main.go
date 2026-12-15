package main

import (
	"net"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"path"
	"path/filepath"
	"strings"
	"time"
)

func endpoint(s string) *url.URL {
	u, e := url.Parse(s)
	if e != nil || u.Scheme != "http" || u.Hostname() != "127.0.0.1" || u.Port() == "" || u.Path != "" || u.RawQuery != "" || u.User != nil || u.Fragment != "" {
		panic("loopback required")
	}
	return u
}

func buildHandler(public, api, ui *url.URL, uiMode, repoRoot string, qualification bool) http.Handler {
	unavailable := func(w http.ResponseWriter, r *http.Request, e error) {
		w.Header().Set("Cache-Control", "no-store")
		http.Error(w, "development service unavailable", 503)
	}
	ap := &httputil.ReverseProxy{Rewrite: func(r *httputil.ProxyRequest) { r.SetURL(api) }, ErrorHandler: unavailable}
	up := &httputil.ReverseProxy{Rewrite: func(r *httputil.ProxyRequest) {
		r.SetURL(ui)
		for _, h := range []string{"Cookie", "Authorization", "Proxy-Authorization", "X-Session-Token", "X-Actor-ID", "Referer"} {
			r.Out.Header.Del(h)
		}
		if r.In.Header.Get("Origin") == public.String() {
			r.Out.Header.Set("Origin", ui.String())
		}
	}, ModifyResponse: func(r *http.Response) error {
		r.Header.Del("Set-Cookie")
		r.Header.Set("Cache-Control", "no-store")
		return nil
	}, ErrorHandler: unavailable}
	mux := http.NewServeMux()
	mux.Handle("/stores", ap)
	mux.Handle("/stores/", ap)
	mux.Handle("/orders", ap)
	mux.Handle("/orders/", ap)
	mux.Handle("/wallet", ap)
	mux.Handle("/captain/availability", ap)
	mux.Handle("/merchant/", ap)
	mux.Handle("/operator/", ap)
	mux.Handle("/me", ap)
	mux.Handle("/me/", ap)
	mux.Handle("/public/", ap)
	mux.Handle("GET /self-service/login/browser", ap)
	mux.Handle("POST /self-service/login", ap)
	mux.Handle("GET /self-service/registration/browser", ap)
	mux.Handle("POST /self-service/registration", ap)
	mux.Handle("GET /self-service/logout/browser", ap)
	mux.Handle("GET /self-service/logout", ap)
	render := func(w http.ResponseWriter, r *http.Request) {
		if o := r.Header.Get("Origin"); o != "" && o != public.String() {
			http.Error(w, "origin forbidden", 403)
			return
		}
		up.ServeHTTP(w, r)
	}
	mux.HandleFunc("GET /{$}", render)
	if uiMode == "vite" {
		cleanRoot := ""
		if repoRoot != "" {
			cleanRoot = path.Clean(filepath.ToSlash(repoRoot))
		}
		mux.HandleFunc("GET /@vite/{asset...}", render)
		mux.HandleFunc("GET /@react-refresh", render)
		mux.HandleFunc("GET /@id/{asset...}", render)
		mux.HandleFunc("GET /src/{asset...}", render)
		mux.HandleFunc("GET /node_modules/{asset...}", render)
		mux.HandleFunc("GET /assets/{asset...}", render)
		mux.HandleFunc("GET /@fs/{asset...}", func(w http.ResponseWriter, r *http.Request) {
			rawAsset := r.PathValue("asset")
			cleaned := path.Clean("/" + rawAsset)
			if cleanRoot == "" || strings.Contains(rawAsset, "..") ||
				(!strings.HasPrefix(cleaned, cleanRoot+"/packages/") && !strings.HasPrefix(cleaned, cleanRoot+"/node_modules/")) {
				http.NotFound(w, r)
				return
			}
			render(w, r)
		})
	} else {
		mux.HandleFunc("GET /hot", render)
		mux.HandleFunc("GET /node_modules/expo-router/entry.bundle", render)
		for _, role := range []string{"merchant", "customer", "captain"} {
			mux.HandleFunc("GET /apps/"+role+"/node_modules/expo-router/entry.bundle", render)
		}
		if qualification {
			mux.HandleFunc("GET /qualification-detail", render)
			mux.HandleFunc("GET /src/lazy-probe.bundle", render)
			mux.HandleFunc("GET /apps/merchant/src/lazy-probe.bundle", render)
			mux.HandleFunc("GET /assets/{$}", func(w http.ResponseWriter, r *http.Request) {
				q, err := url.ParseQuery(r.URL.RawQuery)
				if err != nil || len(q) != 1 || len(q["unstable_path"]) != 1 || (q.Get("unstable_path") != "./assets/qualification.png" && q.Get("unstable_path") != "./apps/merchant/assets/qualification.png") {
					http.NotFound(w, r)
					return
				}
				render(w, r)
			})
		}
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !strings.EqualFold(r.Host, public.Host) {
			http.Error(w, "host forbidden", 403)
			return
		}
		mux.ServeHTTP(w, r)
	})
}

func main() {
	public := endpoint(os.Getenv("DEV_ORIGIN"))
	api := endpoint(os.Getenv("DEV_API"))
	ui := endpoint(os.Getenv("DEV_METRO"))
	uiMode := os.Getenv("DEV_UI_MODE")
	if uiMode == "" {
		uiMode = "metro"
	}
	repoRoot := os.Getenv("DEV_REPO_ROOT")
	if uiMode == "vite" && !filepath.IsAbs(repoRoot) {
		panic("absolute repo root required")
	}
	handler := buildHandler(public, api, ui, uiMode, repoRoot, os.Getenv("DEV_QUALIFICATION") == "1")
	srv := http.Server{Handler: handler, ReadHeaderTimeout: 3 * time.Second}
	l, e := net.Listen("tcp4", public.Host)
	if e != nil {
		panic("listen")
	}
	if srv.Serve(l) != nil {
		panic("serve")
	}
}
