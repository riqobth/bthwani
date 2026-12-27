package identity

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/browser"
)

func TestBrowserRoutesProtectAndMinimizeProviderResponses(t *testing.T) {
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("ETag", "private")
		w.Header().Set("Link", "private")
		if r.URL.Path == "/sessions" {
			_, _ = w.Write([]byte(`[{"id":"session","identity":{"id":"person","traits":{"email":"private"}},"authenticated_at":"now","secret":"private"}]`))
		} else {
			_, _ = w.Write([]byte(`{"id":"session","identity":{"id":"person","traits":{"email":"private"}},"active":true}`))
		}
	}))
	defer provider.Close()
	a := New(nil, provider.URL, provider.Client())
	mux := http.NewServeMux()
	product := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(204) })
	origins := browser.Origins{Local: "http://127.0.0.1:1234"}
	if err := a.RegisterBrowserRoutes(mux, product, origins); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		method, path, origin, token string
		status                      int
	}{
		{"GET", "/sessions", "", "", 200},
		{"GET", "/sessions/whoami", "", "", 200},
		{"GET", "/sessions", "", "native", 401},
		{"POST", "/self-service/login", "", "", 403},
		{"POST", "/self-service/login", "http://evil", "", 403},
		{"POST", "/self-service/login", origins.Local, "", 200},
		{"DELETE", "/sessions/not-a-uuid", origins.Local, "", 400},
		{"POST", "/me/logout", "", "", 403},
		{"POST", "/me/logout", origins.Local, "", 204},
		{"POST", "/me/logout", "", "native", 204},
	} {
		t.Run(tc.method+" "+tc.path+" "+tc.origin+tc.token, func(t *testing.T) {
			r := httptest.NewRequest(tc.method, tc.path, strings.NewReader(""))
			if tc.origin != "" {
				r.Header.Set("Origin", tc.origin)
			}
			if tc.token != "" {
				r.Header.Set("X-Session-Token", tc.token)
			}
			w := httptest.NewRecorder()
			mux.ServeHTTP(w, r)
			if w.Code != tc.status {
				t.Fatalf("status %d, want %d", w.Code, tc.status)
			}
			if tc.method == "GET" && tc.status == 200 {
				if strings.Contains(w.Body.String(), "private") || w.Header().Get("ETag") != "" || w.Header().Get("Link") != "" || w.Header().Get("Cache-Control") != "no-store" {
					t.Fatalf("provider data not minimized: %s %v", w.Body, w.Header())
				}
				if !json.Valid(w.Body.Bytes()) {
					t.Fatal("invalid JSON")
				}
			}
		})
	}
}

func TestBrowserRoutesRejectOversizedSessionResponse(t *testing.T) {
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte(strings.Repeat("x", (1<<20)+1)))
	}))
	defer provider.Close()
	mux := http.NewServeMux()
	if err := New(nil, provider.URL, provider.Client()).RegisterBrowserRoutes(mux, http.NotFoundHandler(), browser.Origins{}); err != nil {
		t.Fatal(err)
	}
	w := httptest.NewRecorder()
	mux.ServeHTTP(w, httptest.NewRequest("GET", "/sessions", nil))
	if w.Code != http.StatusServiceUnavailable {
		t.Fatalf("status %d", w.Code)
	}
}
