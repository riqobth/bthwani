package main

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestStoreCaptainBoundaryGuards(t *testing.T) {
	a := api{identityURL: "http://127.0.0.1:1", client: &http.Client{}}
	a.Handler = a.fulfillmentHandler()

	w := httptest.NewRecorder()
	a.ListStoreCaptains(w, httptest.NewRequest(http.MethodGet, "/stores/1/captains", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.SetStoreCaptain(w, httptest.NewRequest(http.MethodPut, "/stores/1/captains/2", nil), 1, 2)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
}
