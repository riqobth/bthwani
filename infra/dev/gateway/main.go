package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
)

var localSubdomainPattern = regexp.MustCompile(`^[a-z][a-z0-9-]{0,31}$`)
var flowIDPattern = regexp.MustCompile(`^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`)

func endpoint(s string) *url.URL {
	u, e := url.Parse(s)
	if e != nil || u.Scheme != "http" || u.Hostname() != "127.0.0.1" || u.Port() == "" || u.Path != "" || u.RawQuery != "" || u.User != nil || u.Fragment != "" {
		panic("loopback required")
	}
	return u
}

func publicEndpoint(s string) *url.URL {
	u, e := url.Parse(s)
	if e != nil || u.Scheme != "http" || u.User != nil || u.Opaque != "" || u.Path != "" || u.RawPath != "" || u.RawQuery != "" || u.ForceQuery || u.Fragment != "" || u.RawFragment != "" || u.String() != s {
		panic("loopback or .localhost origin required")
	}
	host, port, err := net.SplitHostPort(u.Host)
	if err != nil {
		panic("loopback or .localhost origin required")
	}
	n, err := strconv.ParseUint(port, 10, 16)
	if err != nil || strconv.FormatUint(n, 10) != port || n == 0 {
		panic("loopback or .localhost origin required")
	}
	if host == "127.0.0.1" {
		return u
	}
	if host == "localhost" && port == "13000" {
		return u
	}
	label, ok := strings.CutSuffix(host, ".localhost")
	if !ok || !localSubdomainPattern.MatchString(label) {
		panic("loopback or .localhost origin required")
	}
	return u
}

func qualificationPage(path string) bool {
	return path == "/" || path == "/recovery" || path == "/settings"
}

// Only the gateway knows which configured public origin owns this browser session.
func browserLogoutOrigin(r *http.Response, public *url.URL) error {
	if r.Request == nil || r.Request.Method != http.MethodGet || r.Request.URL.Path != "/self-service/logout/browser" || r.StatusCode != http.StatusOK {
		return nil
	}
	const maxFlowBytes = 1 << 20
	defer r.Body.Close()
	raw, err := io.ReadAll(io.LimitReader(r.Body, maxFlowBytes+1))
	if err != nil || len(raw) > maxFlowBytes {
		return errors.New("unreadable browser logout flow")
	}
	var flow map[string]json.RawMessage
	var target string
	if json.Unmarshal(raw, &flow) != nil || json.Unmarshal(flow["logout_url"], &target) != nil {
		return errors.New("invalid browser logout flow")
	}
	u, err := url.Parse(target)
	if err != nil || u.Path != "/self-service/logout" || u.RawQuery == "" {
		return errors.New("invalid browser logout target")
	}
	canonical := url.URL{Scheme: public.Scheme, Host: public.Host, Path: "/self-service/logout", RawQuery: u.RawQuery}
	flow["logout_url"], err = json.Marshal(canonical.String())
	if err != nil {
		return err
	}
	raw, err = json.Marshal(flow)
	if err != nil {
		return err
	}
	r.Body = io.NopCloser(bytes.NewReader(raw))
	r.ContentLength = int64(len(raw))
	r.Header.Set("Content-Length", strconv.Itoa(len(raw)))
	r.Header.Del("ETag")
	return nil
}

// Kratos uses the configured development origin for browser UI redirects.
// Keep recovery and settings on the role origin that initiated the flow.
func browserRecoveryOrigin(r *http.Response, public *url.URL) {
	location := r.Header.Get("Location")
	u, err := url.Parse(location)
	if err != nil || u.Scheme != "http" || u.Host != "127.0.0.1:60279" ||
		u.User != nil || (u.Path != "/recovery" && u.Path != "/settings") {
		return
	}
	u.Scheme, u.Host = public.Scheme, public.Host
	r.Header.Set("Location", u.String())
}

// Recovery establishes a settings flow through a JSON browser redirect.
// Only rewrite the provider's configured settings URL with a single flow ID.
func browserRecoverySettingsOrigin(r *http.Response, public *url.URL) error {
	if r.Request == nil || r.Request.Method != http.MethodPost ||
		r.Request.URL.Path != "/self-service/recovery" || r.StatusCode != http.StatusUnprocessableEntity {
		return nil
	}
	const maxFlowBytes = 1 << 20
	defer r.Body.Close()
	raw, err := io.ReadAll(io.LimitReader(r.Body, maxFlowBytes+1))
	if err != nil || len(raw) > maxFlowBytes {
		return errors.New("unreadable recovery response")
	}
	var body map[string]json.RawMessage
	if json.Unmarshal(raw, &body) != nil || body == nil {
		return errors.New("invalid recovery response")
	}
	var target string
	if json.Unmarshal(body["redirect_browser_to"], &target) == nil {
		u, err := url.Parse(target)
		if err == nil && u.Scheme == "http" && u.Host == "127.0.0.1:60279" &&
			u.User == nil && u.Path == "/settings" && u.RawPath == "" && u.Fragment == "" {
			q, err := url.ParseQuery(u.RawQuery)
			if err == nil && len(q) == 1 && len(q["flow"]) == 1 && flowIDPattern.MatchString(q.Get("flow")) {
				u.Scheme, u.Host = public.Scheme, public.Host
				body["redirect_browser_to"], err = json.Marshal(u.String())
				if err != nil {
					return err
				}
			}
		}
	}
	raw, err = json.Marshal(body)
	if err != nil {
		return err
	}
	r.Body = io.NopCloser(bytes.NewReader(raw))
	r.ContentLength = int64(len(raw))
	r.Header.Set("Content-Length", strconv.Itoa(len(raw)))
	r.Header.Del("ETag")
	return nil
}

func buildHandler(public, api, ui *url.URL, uiMode, repoRoot string, qualification bool) http.Handler {
	unavailable := func(w http.ResponseWriter, r *http.Request, e error) {
		w.Header().Set("Cache-Control", "no-store")
		http.Error(w, "development service unavailable", 503)
	}
	ap := &httputil.ReverseProxy{Rewrite: func(r *httputil.ProxyRequest) {
		r.SetURL(api)
		if (r.In.Method == http.MethodGet && r.In.URL.Path == "/self-service/logout/browser") ||
			(r.In.Method == http.MethodPost && r.In.URL.Path == "/self-service/recovery") {
			r.Out.Header.Del("Accept-Encoding")
		}
	}, ModifyResponse: func(r *http.Response) error {
		browserRecoveryOrigin(r, public)
		if err := browserRecoverySettingsOrigin(r, public); err != nil {
			return err
		}
		return browserLogoutOrigin(r, public)
	}, ErrorHandler: unavailable}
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
	mux.Handle("/development/", ap)
	mux.Handle("/appearance/", ap)
	mux.Handle("/stores", ap)
	mux.Handle("/stores/", ap)
	mux.Handle("/inquiry-notifications", ap)
	mux.Handle("/store-media/", ap)
	mux.Handle("/orders/", ap)
	mux.Handle("/delivery-locations/", ap)
	mux.Handle("/delivery-arrivals/", ap)
	mux.Handle("/content/", ap)
	mux.Handle("/category-icons/", ap)
	mux.Handle("/logistics/", ap)
	mux.Handle("/mobility/", ap)
	mux.Handle("/wallet", ap)
	mux.Handle("/captain/", ap)
	mux.Handle("/captains/", ap)
	mux.Handle("/customer/", ap)
	mux.Handle("/merchant/", ap)
	mux.Handle("/operator/", ap)
	mux.Handle("/developer/v1/", ap)
	mux.Handle("POST /rides/fare-estimate", ap)
	mux.Handle("/service-areas/", ap)
	mux.Handle("/shopping/", ap)
	mux.Handle("/reservations/", ap)
	mux.Handle("/classifieds/categories", ap)
	mux.Handle("/classifieds/listings", ap)
	mux.Handle("/classifieds/listings/", ap)
	mux.Handle("/me", ap)
	mux.Handle("/me/", ap)
	mux.Handle("/identity/staff-invitations/", ap)
	mux.Handle("/identity/support-access", ap)
	mux.Handle("/identity/support-access/", ap)
	mux.Handle("/finance/gift-credits", ap)
	mux.Handle("/finance/gift-credits/", ap)
	mux.Handle("/finance/gift-credit-invitations/claim", ap)
	mux.Handle("/promotions/loyalty/", ap)
	mux.Handle("/promotions/campaigns/budget/", ap)
	mux.Handle("/fulfillment/stores/", ap)
	mux.Handle("/public/", ap)
	mux.Handle("/catalogue/categories", ap)
	mux.Handle("/catalogue/products/", ap)
	mux.Handle("/discovery-categories", ap)
	mux.Handle("/sessions", ap)
	mux.Handle("/sessions/", ap)
	mux.Handle("/self-service/login/browser", ap)
	mux.Handle("/self-service/login", ap)
	mux.Handle("/self-service/registration/browser", ap)
	mux.Handle("/self-service/registration", ap)
	mux.Handle("/self-service/settings/browser", ap)
	mux.Handle("/self-service/settings", ap)
	mux.Handle("/self-service/settings/flows", ap)
	mux.Handle("/self-service/recovery/browser", ap)
	mux.Handle("/self-service/recovery/flows", ap)
	mux.Handle("/self-service/recovery", ap)
	mux.Handle("/self-service/verification/browser", ap)
	mux.Handle("/self-service/verification/flows", ap)
	mux.Handle("/self-service/verification", ap)
	mux.Handle("/self-service/logout/browser", ap)
	mux.Handle("/self-service/logout", ap)
	renderUI := func(w http.ResponseWriter, r *http.Request, allowPost bool) {
		if r.Method != http.MethodGet && (!allowPost || r.Method != http.MethodPost) {
			http.NotFound(w, r)
			return
		}
		if o := r.Header.Get("Origin"); o != "" && o != public.String() {
			http.Error(w, "origin forbidden", 403)
			return
		}
		up.ServeHTTP(w, r)
	}
	render := func(w http.ResponseWriter, r *http.Request) {
		renderUI(w, r, false)
	}
	apiOrPage := func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodGet && strings.Contains(r.Header.Get("Accept"), "text/html") {
			render(w, r)
			return
		}
		ap.ServeHTTP(w, r)
	}
	mux.HandleFunc("/orders", apiOrPage)
	mux.HandleFunc("/draft-orders/", apiOrPage)
	if uiMode == "vite" {
		cleanRoot := ""
		if repoRoot != "" {
			cleanRoot = path.Clean(filepath.ToSlash(repoRoot))
		}
		mux.HandleFunc("/@vite/", render)
		mux.HandleFunc("/@react-refresh", render)
		mux.HandleFunc("/@id/", render)
		mux.HandleFunc("/src/", render)
		mux.HandleFunc("/node_modules/", render)
		mux.HandleFunc("/assets/", render)
		mux.HandleFunc("/@fs/", func(w http.ResponseWriter, r *http.Request) {
			if r.Method != http.MethodGet {
				http.NotFound(w, r)
				return
			}
			rawAsset := strings.TrimPrefix(r.URL.Path, "/@fs/")
			cleaned := path.Clean("/" + rawAsset)
			if cleanRoot == "" || strings.Contains(rawAsset, "..") ||
				(!strings.HasPrefix(cleaned, cleanRoot+"/packages/") && !strings.HasPrefix(cleaned, cleanRoot+"/node_modules/")) {
				http.NotFound(w, r)
				return
			}
			render(w, r)
		})
		mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
			if r.Method != http.MethodGet || (!qualification && (strings.Contains(r.URL.Path, "..") || strings.HasPrefix(r.URL.Path, "/@fs/"))) || (qualification && !qualificationPage(r.URL.Path)) {
				http.NotFound(w, r)
				return
			}
			render(w, r)
		})
	} else {
		mux.HandleFunc("/hot", render)
		mux.HandleFunc("/node_modules/expo-router/entry.bundle", render)
		for _, role := range []string{"merchant", "customer", "captain"} {
			mux.HandleFunc("/apps/"+role+"/node_modules/expo-router/entry.bundle", render)
		}
		if qualification {
			mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
				if r.Method != http.MethodGet || !qualificationPage(r.URL.Path) {
					http.NotFound(w, r)
					return
				}
				render(w, r)
			})
			mux.HandleFunc("/qualification-detail", render)
			mux.HandleFunc("/src/lazy-probe.bundle", render)
			mux.HandleFunc("/apps/merchant/src/lazy-probe.bundle", render)
			mux.HandleFunc("/assets/", func(w http.ResponseWriter, r *http.Request) {
				if r.Method != http.MethodGet {
					http.NotFound(w, r)
					return
				}
				q, err := url.ParseQuery(r.URL.RawQuery)
				if r.URL.Path != "/assets/" || err != nil || len(q) != 1 || len(q["unstable_path"]) != 1 || (q.Get("unstable_path") != "./assets/qualification.png" && q.Get("unstable_path") != "./apps/merchant/assets/qualification.png") {
					http.NotFound(w, r)
					return
				}
				render(w, r)
			})
		} else {
			mux.HandleFunc("/assets/", render)
			mux.HandleFunc("/_expo/", render)
			mux.HandleFunc("/favicon.ico", render)
			mux.HandleFunc("/symbolicate", func(w http.ResponseWriter, r *http.Request) {
				renderUI(w, r, true)
			})
			mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
				if r.Method != http.MethodGet || strings.Contains(r.URL.Path, "..") || strings.HasPrefix(r.URL.Path, "/@fs/") || (strings.HasPrefix(r.URL.Path, "/src/") && !strings.HasSuffix(r.URL.Path, ".bundle")) {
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
		if strings.HasPrefix(r.URL.Path, "/@fs/") && strings.Contains(r.URL.Path, "..") {
			http.NotFound(w, r)
			return
		}
		mux.ServeHTTP(w, r)
	})
}

func buildHostRouter(handlers map[string]http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		h, ok := handlers[strings.ToLower(r.Host)]
		if !ok {
			http.Error(w, "host forbidden", 403)
			return
		}
		h.ServeHTTP(w, r)
	})
}

type routeSpec struct {
	Hosts []string `json:"hosts"`
	UI    string   `json:"ui"`
	Mode  string   `json:"mode"`
}

func main() {
	api := endpoint(os.Getenv("DEV_API"))
	repoRoot := os.Getenv("DEV_REPO_ROOT")
	if rawRoutes := os.Getenv("DEV_ROUTES"); rawRoutes != "" {
		listen := os.Getenv("DEV_LISTEN")
		if listen == "" {
			listen = "127.0.0.1:60279"
		}
		listenAddr := endpoint("http://" + listen).Host
		var routes []routeSpec
		if err := json.Unmarshal([]byte(rawRoutes), &routes); err != nil || len(routes) == 0 {
			panic("invalid DEV_ROUTES")
		}
		handlers := make(map[string]http.Handler)
		for _, rt := range routes {
			ui := endpoint(rt.UI)
			mode := rt.Mode
			if mode == "" {
				mode = "metro"
			}
			if mode == "vite" && !filepath.IsAbs(repoRoot) {
				panic("absolute repo root required")
			}
			for _, host := range rt.Hosts {
				pub := publicEndpoint("http://" + host)
				key := strings.ToLower(pub.Host)
				if _, exists := handlers[key]; exists {
					panic("duplicate route host")
				}
				handlers[key] = buildHandler(pub, api, ui, mode, repoRoot, false)
			}
		}
		srv := http.Server{Handler: buildHostRouter(handlers), ReadHeaderTimeout: 3 * time.Second}
		l, e := net.Listen("tcp4", listenAddr)
		if e != nil {
			panic("listen")
		}
		// Opt-in loopback listener for the existing restricted browser Maps key.
		if mapsListen := os.Getenv("DEV_OPERATOR_MAPS_LISTEN"); mapsListen != "" {
			if mapsListen != "127.0.0.1:13000" {
				panic("invalid operator maps listener")
			}
			maps, err := net.Listen("tcp4", mapsListen)
			if err != nil {
				panic("operator maps listen")
			}
			go func() { _ = srv.Serve(maps) }()
		}
		if srv.Serve(l) != nil {
			panic("serve")
		}
		return
	}

	public := publicEndpoint(os.Getenv("DEV_ORIGIN"))
	ui := endpoint(os.Getenv("DEV_METRO"))
	uiMode := os.Getenv("DEV_UI_MODE")
	if uiMode == "" {
		uiMode = "metro"
	}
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
