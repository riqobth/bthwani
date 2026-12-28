package main

import (
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"testing"
)

func TestRidePageAndFareEstimateUseTheirOwners(t *testing.T) {
	ui := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = io.WriteString(w, "customer UI")
	}))
	defer ui.Close()
	api := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = io.WriteString(w, "API")
	}))
	defer api.Close()
	uiURL, _ := url.Parse(ui.URL)
	apiURL, _ := url.Parse(api.URL)
	public, _ := url.Parse("http://customer.localhost:60279")
	handler := buildHandler(public, apiURL, uiURL, "metro", "", false)
	for _, tc := range []struct {
		method, path, body string
	}{
		{http.MethodGet, "/rides", "customer UI"},
		{http.MethodPost, "/rides/fare-estimate", "API"},
	} {
		req := httptest.NewRequest(tc.method, public.String()+tc.path, nil)
		res := httptest.NewRecorder()
		handler.ServeHTTP(res, req)
		if res.Code != http.StatusOK || res.Body.String() != tc.body {
			t.Errorf("%s %s: got %d %q", tc.method, tc.path, res.Code, res.Body.String())
		}
	}
}
