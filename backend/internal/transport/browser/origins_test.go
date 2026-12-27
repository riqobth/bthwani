package browser

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestOriginsWriteAllowed(t *testing.T) {
	origins := Origins{Local: "http://127.0.0.1:1234", Allowed: []string{"http://customer.localhost:1234"}}
	for _, tc := range []struct {
		method, origin, cookie string
		allowed                bool
	}{
		{"GET", "http://untrusted", "session=x", true},
		{"POST", "", "", true},
		{"POST", "", "session=x", false},
		{"PUT", "http://customer.localhost:1234", "session=x", true},
		{"DELETE", "http://untrusted", "", false},
		{"PATCH", "http://127.0.0.1:1234", "session=x", false},
	} {
		r := httptest.NewRequest(tc.method, "/", nil)
		if tc.origin != "" {
			r.Header.Set("Origin", tc.origin)
		}
		if tc.cookie != "" {
			r.Header.Set("Cookie", tc.cookie)
		}
		if got := origins.WriteAllowed(r); got != tc.allowed {
			t.Errorf("%+v: got %v", tc, got)
		}
	}
	r := httptest.NewRequest(http.MethodPost, "/", nil)
	r.Header.Add("Origin", "http://customer.localhost:1234")
	r.Header.Add("Origin", "http://untrusted")
	if origins.WriteAllowed(r) {
		t.Fatal("multiple origins accepted")
	}
	if !(Origins{Local: "http://127.0.0.1:1234"}).Allows("http://127.0.0.1:1234") {
		t.Fatal("local origin rejected")
	}
}
