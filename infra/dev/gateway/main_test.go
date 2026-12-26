package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"testing"
)

func TestGatewayRoutingAndGuards(t *testing.T) {
	var seen []struct {
		method string
		path   string
		cookie string
		origin string
	}
	ui := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		seen = append(seen, struct {
			method string
			path   string
			cookie string
			origin string
		}{r.Method, r.URL.Path, r.Header.Get("Cookie"), r.Header.Get("Origin")})
		w.Header().Set("Set-Cookie", "evil=1")
		w.WriteHeader(200)
	}))
	defer ui.Close()
	api := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(204)
	}))
	defer api.Close()

	publicURL := publicEndpoint("http://127.0.0.1:60279")
	apiURL, _ := url.Parse(api.URL)
	uiURL, _ := url.Parse(ui.URL)

	req := func(h http.Handler, host, method, target, origin, cookie string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, target, nil)
		r.Host = host
		if origin != "" {
			r.Header.Set("Origin", origin)
		}
		if cookie != "" {
			r.Header.Set("Cookie", cookie)
		}
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		return w
	}

	metroLive := buildHandler(publicURL, apiURL, uiURL, "metro", "", false)
	for _, path := range []string{"/store-media/public/1,2", "/store-media/1/logo/abc", "/captain/availability", "/captain/mission-history", "/content/banners", "/category-icons/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/image", "/operator/category-icons", "/customer/orders/1/items/2/synthetic-refund", "/delivery-locations/7", "/delivery-arrivals/7/challenge", "/logistics/parcels", "/mobility/rides"} {
		if w := req(metroLive, publicURL.Host, "GET", path, "", ""); w.Code != 204 {
			t.Fatalf("product route %s expected API 204 got %d", path, w.Code)
		}
	}
	for _, allowed := range []struct {
		method string
		path   string
	}{
		{"GET", "/"},
		{"GET", "/assets/logo.png"},
		{"GET", "/_expo/static/js/web/app.js"},
		{"GET", "/checkout"},
		{"POST", "/symbolicate"},
	} {
		w := req(metroLive, publicURL.Host, allowed.method, allowed.path, publicURL.String(), "ory_kratos_session=secret")
		if w.Code != 200 {
			t.Fatalf("metro live %s %s expected 200 got %d", allowed.method, allowed.path, w.Code)
		}
		if w.Header().Get("Set-Cookie") != "" {
			t.Fatalf("Set-Cookie leaked on %s", allowed.path)
		}
	}
	for _, rec := range seen {
		if rec.cookie != "" {
			t.Fatalf("Cookie forwarded to Metro on %s", rec.path)
		}
		if rec.origin != uiURL.String() {
			t.Fatalf("Origin not rewritten to UI origin on %s: %q", rec.path, rec.origin)
		}
	}
	if w := req(metroLive, publicURL.Host, "GET", "/src/main.tsx", "", ""); w.Code != 404 {
		t.Fatalf("metro /src/main.tsx expected 404 got %d", w.Code)
	}
	if w := req(metroLive, publicURL.Host, "GET", "/@fs/repo/packages/api-client/src/index.ts", "", ""); w.Code != 404 {
		t.Fatalf("metro /@fs expected 404 got %d", w.Code)
	}
	if w := req(metroLive, publicURL.Host, "GET", "/", "http://example.invalid", ""); w.Code != 403 {
		t.Fatalf("metro cross-origin expected 403 got %d", w.Code)
	}

	metroQual := buildHandler(publicURL, apiURL, uiURL, "metro", "", true)
	if w := req(metroQual, publicURL.Host, "GET", "/src/main.tsx", "", ""); w.Code != 404 {
		t.Fatalf("metro qual /src/main.tsx expected 404 got %d", w.Code)
	}
	if w := req(metroQual, publicURL.Host, "GET", "/assets/?unstable_path=./assets/unknown.png", "", ""); w.Code != 404 {
		t.Fatalf("metro qual unknown asset expected 404 got %d", w.Code)
	}
	if w := req(metroQual, publicURL.Host, "GET", "/@fs/repo/packages/api-client/src/index.ts", "", ""); w.Code != 404 {
		t.Fatalf("metro qual /@fs expected 404 got %d", w.Code)
	}

	seen = nil
	vite := buildHandler(publicURL, apiURL, uiURL, "vite", "/workspace/bthwani", false)
	for _, allowed := range []string{
		"/",
		"/checkout",
		"/@vite/client",
		"/@react-refresh",
		"/src/main.tsx",
		"/node_modules/.pnpm/react/index.js",
		"/@fs/workspace/bthwani/packages/api-client/src/index.ts",
		"/@fs/workspace/bthwani/node_modules/.pnpm/vite/client.js",
	} {
		w := req(vite, publicURL.Host, "GET", allowed, publicURL.String(), "ory_kratos_session=secret")
		if w.Code != 200 {
			t.Fatalf("vite allowed path %s expected 200 got %d", allowed, w.Code)
		}
		if w.Header().Get("Set-Cookie") != "" {
			t.Fatalf("Set-Cookie leaked on %s", allowed)
		}
	}
	for _, rec := range seen {
		if rec.cookie != "" {
			t.Fatalf("Cookie forwarded to Vite on %s", rec.path)
		}
		if rec.origin != uiURL.String() {
			t.Fatalf("Origin not rewritten to UI origin on %s: %q", rec.path, rec.origin)
		}
	}

	for _, denied := range []string{
		"/@fs/etc/passwd",
		"/@fs/workspace/bthwani/backend/cmd/api/main.go",
		"/@fs/workspace/bthwani/packages/../../etc/passwd",
		"/@fs/workspace/bthwani/packages/../backend/cmd/api/main.go",
	} {
		w := req(vite, publicURL.Host, "GET", denied, "", "")
		if w.Code == http.StatusTemporaryRedirect {
			w = req(vite, publicURL.Host, "GET", w.Header().Get("Location"), "", "")
		}
		if w.Code != 404 {
			t.Fatalf("vite denied path %s expected 404 got %d", denied, w.Code)
		}
	}
	if w := req(vite, publicURL.Host, "GET", "/src/main.tsx", "http://example.invalid", ""); w.Code != 403 {
		t.Fatalf("vite cross-origin expected 403 got %d", w.Code)
	}
}

func TestHostRouter(t *testing.T) {
	customerUI := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { _, _ = w.Write([]byte("customer")) }))
	defer customerUI.Close()
	merchantUI := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { _, _ = w.Write([]byte("merchant")) }))
	defer merchantUI.Close()
	operatorUI := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { _, _ = w.Write([]byte("operator")) }))
	defer operatorUI.Close()
	api := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(204) }))
	defer api.Close()

	apiURL := endpoint(api.URL)
	router := buildHostRouter(map[string]http.Handler{
		"customer.localhost:60279": buildHandler(publicEndpoint("http://customer.localhost:60279"), apiURL, endpoint(customerUI.URL), "metro", "", false),
		"127.0.0.1:60279":          buildHandler(publicEndpoint("http://127.0.0.1:60279"), apiURL, endpoint(customerUI.URL), "metro", "", false),
		"merchant.localhost:60279": buildHandler(publicEndpoint("http://merchant.localhost:60279"), apiURL, endpoint(merchantUI.URL), "metro", "", false),
		"operator.localhost:60279": buildHandler(publicEndpoint("http://operator.localhost:60279"), apiURL, endpoint(operatorUI.URL), "vite", "/workspace/bthwani", false),
	})

	for _, tc := range []struct {
		host string
		code int
		body string
	}{
		{"customer.localhost:60279", 200, "customer"},
		{"127.0.0.1:60279", 200, "customer"},
		{"merchant.localhost:60279", 200, "merchant"},
		{"operator.localhost:60279", 200, "operator"},
		{"evil.invalid:60279", 403, ""},
	} {
		r := httptest.NewRequest(http.MethodGet, "/", nil)
		r.Host = tc.host
		w := httptest.NewRecorder()
		router.ServeHTTP(w, r)
		if w.Code != tc.code {
			t.Fatalf("host %s: got %d want %d", tc.host, w.Code, tc.code)
		}
		if tc.body != "" && w.Body.String() != tc.body {
			t.Fatalf("host %s: got body %q want %q", tc.host, w.Body.String(), tc.body)
		}
	}
}

// A stopped development service must report its own failure without making
// the other service unavailable or allowing browsers to cache the failure.
func TestGatewayUnavailableService(t *testing.T) {
	public := endpoint("http://127.0.0.1:60279")
	for _, tc := range []struct {
		name    string
		stopAPI bool
	}{
		{"api unavailable", true},
		{"ui unavailable", false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			api := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				w.WriteHeader(http.StatusNoContent)
			}))
			defer api.Close()
			ui := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				w.WriteHeader(http.StatusOK)
			}))
			defer ui.Close()
			handler := buildHandler(public, endpoint(api.URL), endpoint(ui.URL), "metro", "", false)
			request := func(target string, expected int) {
				t.Helper()
				r := httptest.NewRequest(http.MethodGet, target, nil)
				r.Host = public.Host
				w := httptest.NewRecorder()
				handler.ServeHTTP(w, r)
				if w.Code != expected {
					t.Fatalf("%s: got %d, want %d", target, w.Code, expected)
				}
				if expected == http.StatusServiceUnavailable {
					if w.Header().Get("Cache-Control") != "no-store" || w.Body.String() != "development service unavailable\n" {
						t.Fatal("unavailable service must return a non-cacheable, generic failure")
					}
				}
			}
			request("/stores", http.StatusNoContent)
			request("/appearance/apps/customer", http.StatusNoContent)
			request("/", http.StatusOK)
			if tc.stopAPI {
				api.Close()
				request("/stores", http.StatusServiceUnavailable)
				request("/", http.StatusOK)
			} else {
				ui.Close()
				request("/", http.StatusServiceUnavailable)
				request("/stores", http.StatusNoContent)
			}
		})
	}
}

func TestBrowserLogoutUsesConfiguredPublicOrigin(t *testing.T) {
	const provider = "http://127.0.0.1:60279"
	api := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`{"logout_url":"` + provider + `/self-service/logout?token=fixture%2Btoken","logout_token":"fixture+token"}`))
	}))
	defer api.Close()
	for _, origin := range []string{provider, "http://merchant.localhost:60279", "http://operator.localhost:60279"} {
		t.Run(origin, func(t *testing.T) {
			public := publicEndpoint(origin)
			h := buildHandler(public, endpoint(api.URL), endpoint(api.URL), "metro", "", false)
			r := httptest.NewRequest(http.MethodGet, origin+"/self-service/logout/browser", nil)
			w := httptest.NewRecorder()
			h.ServeHTTP(w, r)
			var body map[string]string
			if w.Code != http.StatusOK || json.Unmarshal(w.Body.Bytes(), &body) != nil {
				t.Fatalf("expected logout flow, got HTTP %d", w.Code)
			}
			if body["logout_url"] != origin+"/self-service/logout?token=fixture%2Btoken" || body["logout_token"] != "fixture+token" {
				t.Fatal("logout flow must target the configured public origin and preserve token encoding")
			}
		})
	}
}

func TestRecoveryRoutesAndRoleRedirects(t *testing.T) {
	api := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/self-service/recovery/browser" {
			w.Header().Set("Location", "http://127.0.0.1:60279/recovery?flow=fixture")
			w.WriteHeader(http.StatusSeeOther)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	}))
	defer api.Close()
	public := publicEndpoint("http://operator.localhost:60279")
	h := buildHandler(public, endpoint(api.URL), endpoint(api.URL), "vite", "/workspace/bthwani", false)
	for _, path := range []string{"/self-service/recovery/flows?id=fixture", "/self-service/recovery?flow=fixture", "/self-service/settings/flows?id=fixture"} {
		r := httptest.NewRequest(http.MethodGet, public.String()+path, nil)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Code != http.StatusNoContent {
			t.Fatalf("%s not proxied: %d", path, w.Code)
		}
	}
	r := httptest.NewRequest(http.MethodGet, public.String()+"/self-service/recovery/browser", nil)
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	if w.Code != http.StatusSeeOther || w.Header().Get("Location") != public.String()+"/recovery?flow=fixture" {
		t.Fatal("recovery redirect did not retain role origin")
	}
	for _, location := range []string{"https://evil.invalid/recovery", "http://127.0.0.1:60279/other", "http://attacker.invalid/settings"} {
		response := &http.Response{Header: http.Header{"Location": []string{location}}}
		browserRecoveryOrigin(response, public)
		if response.Header.Get("Location") != location {
			t.Fatal("unexpected redirect rewrite")
		}
	}
}

func TestRecoverySettingsRedirectIsRestricted(t *testing.T) {
	const id = "12345678-1234-1234-1234-123456789abc"
	public := publicEndpoint("http://operator.localhost:60279")
	for _, tc := range []struct{ target, want string }{
		{"http://127.0.0.1:60279/settings?flow=" + id, public.String() + "/settings?flow=" + id},
		{"http://evil.invalid/settings?flow=" + id, "http://evil.invalid/settings?flow=" + id},
		{"http://127.0.0.1:60279/settings?flow=bad", "http://127.0.0.1:60279/settings?flow=bad"},
		{"http://127.0.0.1:60279/settings?flow=" + id + "&next=evil", "http://127.0.0.1:60279/settings?flow=" + id + "&next=evil"},
	} {
		api := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(http.StatusUnprocessableEntity)
			_ = json.NewEncoder(w).Encode(map[string]string{"redirect_browser_to": tc.target})
		}))
		h := buildHandler(public, endpoint(api.URL), endpoint(api.URL), "vite", "/workspace/bthwani", false)
		r := httptest.NewRequest(http.MethodPost, public.String()+"/self-service/recovery?flow=fixture", nil)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		api.Close()
		var result map[string]string
		if w.Code != http.StatusUnprocessableEntity || json.Unmarshal(w.Body.Bytes(), &result) != nil || result["redirect_browser_to"] != tc.want {
			t.Fatalf("unexpected recovery redirect for %s", tc.target)
		}
	}
}

func TestQualificationRecoveryPages(t *testing.T) {
	ui := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
	}))
	defer ui.Close()
	public := publicEndpoint("http://operator.localhost:60279")
	for _, mode := range []string{"metro", "vite"} {
		h := buildHandler(public, endpoint(ui.URL), endpoint(ui.URL), mode, "/workspace/bthwani", true)
		for _, tc := range []struct {
			method, path string
			status       int
		}{
			{"GET", "/", 200}, {"GET", "/recovery?flow=fixture", 200}, {"GET", "/settings?flow=fixture", 200},
			{"POST", "/recovery", 404}, {"POST", "/settings", 404},
			{"GET", "/recovery/", 404}, {"GET", "/settings/extra", 404}, {"GET", "/other", 404},
		} {
			r := httptest.NewRequest(tc.method, public.String()+tc.path, nil)
			w := httptest.NewRecorder()
			h.ServeHTTP(w, r)
			if w.Code != tc.status {
				t.Fatalf("%s %s %s: got %d want %d", mode, tc.method, tc.path, w.Code, tc.status)
			}
		}
	}
}

func TestOperatorMapsPreviewOrigin(t *testing.T) {
	for _, origin := range []string{"http://localhost:13000", "http://127.0.0.1:13000"} {
		if got := publicEndpoint(origin).String(); got != origin {
			t.Fatalf("unexpected preview origin %q", got)
		}
	}
	for _, origin := range []string{"http://localhost:13001", "http://example.com:13000", "https://localhost:13000"} {
		t.Run(origin, func(t *testing.T) {
			defer func() {
				if recover() == nil {
					t.Fatal("expected origin to be rejected")
				}
			}()
			publicEndpoint(origin)
		})
	}
}
