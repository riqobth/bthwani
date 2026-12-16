package main

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestPublicAndOperatorBoundaryGuards(t *testing.T) {
	a := newAPI(nil, "http://127.0.0.1:1", &http.Client{})

	w := httptest.NewRecorder()
	a.GetPublishedStore(w, httptest.NewRequest(http.MethodGet, "/public/stores/0", nil), 0, httpapi.GetPublishedStoreParams{})
	assertRejection(t, w, http.StatusBadRequest, httpapi.InvalidInput)

	w = httptest.NewRecorder()
	a.GetPublishedStore(w, httptest.NewRequest(http.MethodGet, "/public/stores/9007199254740992", nil), 9007199254740992, httpapi.GetPublishedStoreParams{})
	assertRejection(t, w, http.StatusBadRequest, httpapi.InvalidInput)

	w = httptest.NewRecorder()
	a.ListStoreSubmissions(w, httptest.NewRequest(http.MethodGet, "/operator/store-submissions", nil))
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.DecideStoreSubmission(w, httptest.NewRequest(http.MethodPost, "/operator/store-submissions/1/decision", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
}
