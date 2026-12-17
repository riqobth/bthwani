package main

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestCatalogBoundaryGuards(t *testing.T) {
	a := newAPI(nil, "http://127.0.0.1:1", &http.Client{})

	w := httptest.NewRecorder()
	a.ListPublicStoreItems(w, httptest.NewRequest(http.MethodGet, "/public/stores/0/items", nil), 0, httpapi.ListPublicStoreItemsParams{})
	assertRejection(t, w, http.StatusBadRequest, httpapi.InvalidInput)

	w = httptest.NewRecorder()
	a.ListStoreItems(w, httptest.NewRequest(http.MethodGet, "/stores/1/items", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.CreateStoreItem(w, httptest.NewRequest(http.MethodPost, "/stores/1/items", nil), 1, httpapi.CreateStoreItemParams{})
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.UpdateStoreItem(w, httptest.NewRequest(http.MethodPut, "/stores/1/items/1", nil), 1, 1, httpapi.UpdateStoreItemParams{})
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
}
