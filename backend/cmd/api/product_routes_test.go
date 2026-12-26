package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestProductRoutesReachRoleHandlers(t *testing.T) {
	mux := http.NewServeMux()
	registerProductRoutes(mux, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(http.StatusAccepted) }))
	for _, path := range []string{
		"/customer/orders/1/items/2/synthetic-refund",
		"/merchant/orders/1/items/2/synthetic-refund",
		"/operator/orders/1/items/2/synthetic-refund",
		"/store-media/public/1,2", "/store-media/1/logo/abc", "/orders/1", "/delivery-arrivals/1/challenge", "/stores/1", "/captain/earnings",
		"/shopping/requests", "/shopping/requests/by-key/abc", "/operator/shopping/requests",
		"/catalogue/categories", "/discovery-categories", "/category-icons/test/image",
	} {
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, httptest.NewRequest(http.MethodGet, path, nil))
		if w.Code != http.StatusAccepted {
			t.Errorf("%s: got %d", path, w.Code)
		}
	}
	w := httptest.NewRecorder()
	mux.ServeHTTP(w, httptest.NewRequest(http.MethodGet, "/identity/unknown", nil))
	if w.Code != http.StatusNotFound {
		t.Fatalf("unexpected identity route: %d", w.Code)
	}
}
