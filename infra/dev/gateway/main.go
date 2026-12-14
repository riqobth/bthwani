package main

import (
	"net"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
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
func main() {
	public := endpoint(os.Getenv("DEV_ORIGIN"))
	api := endpoint(os.Getenv("DEV_API"))
	metro := endpoint(os.Getenv("DEV_METRO"))
	unavailable := func(w http.ResponseWriter, r *http.Request, e error) {
		w.Header().Set("Cache-Control", "no-store")
		http.Error(w, "development service unavailable", 503)
	}
	ap := &httputil.ReverseProxy{Rewrite: func(r *httputil.ProxyRequest) { r.SetURL(api) }, ErrorHandler: unavailable}
	mp := &httputil.ReverseProxy{Rewrite: func(r *httputil.ProxyRequest) {
		r.SetURL(metro)
		for _, h := range []string{"Cookie", "Authorization", "Proxy-Authorization", "X-Session-Token", "X-Actor-ID", "Referer"} {
			r.Out.Header.Del(h)
		}
		if r.In.Header.Get("Origin") == public.String() {
			r.Out.Header.Set("Origin", metro.String())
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
	mux.Handle("/public/", ap)
	mux.Handle("GET /self-service/login/browser", ap)
	mux.Handle("POST /self-service/login", ap)
	mux.Handle("GET /self-service/logout/browser", ap)
	mux.Handle("GET /self-service/logout", ap)
	render := func(w http.ResponseWriter, r *http.Request) {
		if o := r.Header.Get("Origin"); o != "" && o != public.String() {
			http.Error(w, "origin forbidden", 403)
			return
		}
		mp.ServeHTTP(w, r)
	}
	mux.HandleFunc("GET /{$}", render)
	mux.HandleFunc("GET /hot", render)
	mux.HandleFunc("GET /node_modules/expo-router/entry.bundle", render)
	for _, role := range []string{"merchant", "customer", "captain"} {
		mux.HandleFunc("GET /apps/"+role+"/node_modules/expo-router/entry.bundle", render)
	}
	if os.Getenv("DEV_QUALIFICATION") == "1" {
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
	srv := http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !strings.EqualFold(r.Host, public.Host) {
			http.Error(w, "host forbidden", 403)
			return
		}
		mux.ServeHTTP(w, r)
	}), ReadHeaderTimeout: 3 * time.Second}
	l, e := net.Listen("tcp4", public.Host)
	if e != nil {
		panic("listen")
	}
	if srv.Serve(l) != nil {
		panic("serve")
	}
}
