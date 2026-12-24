package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestBrowserWriteAllowed(t *testing.T) {
	const origin = "http://customer.localhost:60279"
	for _, method := range []string{http.MethodPost, http.MethodPut, http.MethodPatch, http.MethodDelete} {
		for _, path := range []string{"/logistics/service-requests", "/logistics/service-requests/1/documents", "/logistics/parcels", "/mobility/rides", "/operator/logistics/service-policies"} {
			for _, tc := range []struct {
				name          string
				cookie, token bool
				origins       []string
				allowed       bool
			}{
				{"native token", false, true, nil, true},
				{"cookie without origin", true, false, nil, false},
				{"untrusted origin", true, false, []string{"http://external.invalid"}, false},
				{"untrusted origin without cookie", false, true, []string{"http://external.invalid"}, false},
				{"multiple origins", true, false, []string{origin, origin}, false},
				{"trusted browser", true, false, []string{origin}, true},
			} {
				t.Run(method+" "+path+" "+tc.name, func(t *testing.T) {
					r := httptest.NewRequest(method, path, nil)
					if tc.cookie {
						r.AddCookie(&http.Cookie{Name: "session", Value: "test"})
					}
					if tc.token {
						r.Header.Set("X-Session-Token", "test")
					}
					for _, value := range tc.origins {
						r.Header.Add("Origin", value)
					}
					if browserWriteAllowed(r, "http://127.0.0.1:1", []string{origin}) != tc.allowed {
						t.Fatal("unexpected browser write decision")
					}
				})
			}
		}
	}
}
