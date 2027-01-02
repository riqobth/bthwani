package main

import (
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"testing"
)

func TestPagesAndAPIUseTheirOwners(t *testing.T) {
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
		method, path, accept, body string
	}{
		{http.MethodGet, "/rides", "text/html", "customer UI"},
		{http.MethodPost, "/rides/fare-estimate", "application/json", "API"},
		{http.MethodGet, "/orders", "text/html", "customer UI"},
		{http.MethodGet, "/orders", "application/json", "API"},
		{http.MethodGet, "/inquiry-notifications?before=1", "application/json", "API"},
		{http.MethodGet, "/reservations/offers?after=0", "application/json", "API"},
		{http.MethodGet, "/reservations/offers/12", "application/json", "API"},
		{http.MethodGet, "/reservations/offers/12/availability?mode=date_range", "application/json", "API"},
		{http.MethodGet, "/classifieds/categories", "application/json", "API"},
		{http.MethodGet, "/classifieds/listings?after=0", "application/json", "API"},
		{http.MethodGet, "/classifieds/listings/12", "application/json", "API"},
		{http.MethodPost, "/orders", "application/json", "API"},
		{http.MethodPost, "/identity/staff-invitations/preview", "application/json", "API"},
		{http.MethodPost, "/identity/staff-invitations/claim", "application/json", "API"},
		{http.MethodPost, "/finance/gift-credit-invitations/claim", "application/json", "API"},
		{http.MethodPost, "/finance/gift-credits/12/invitation", "application/json", "API"},
		{http.MethodGet, "/draft-orders/example", "text/html", "customer UI"},
		{http.MethodGet, "/draft-orders/example", "application/json", "API"},
	} {
		req := httptest.NewRequest(tc.method, public.String()+tc.path, nil)
		req.Header.Set("Accept", tc.accept)
		res := httptest.NewRecorder()
		handler.ServeHTTP(res, req)
		if res.Code != http.StatusOK || res.Body.String() != tc.body {
			t.Errorf("%s %s: got %d %q", tc.method, tc.path, res.Code, res.Body.String())
		}
	}
}
