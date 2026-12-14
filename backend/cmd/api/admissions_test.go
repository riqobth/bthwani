package main

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestAdmissionBoundaryGuards(t *testing.T) {
	a := newAPI(nil, "http://127.0.0.1:1", &http.Client{})

	for _, tc := range []struct {
		call func(http.ResponseWriter, *http.Request)
		path string
	}{
		{a.ListOperatorMerchants, "/operator/merchants"},
		{a.ListOperatorCaptains, "/operator/captains"},
	} {
		w := httptest.NewRecorder()
		tc.call(w, httptest.NewRequest(http.MethodGet, tc.path, nil))
		assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
	}

	w := httptest.NewRecorder()
	a.SetMerchantState(w, httptest.NewRequest(http.MethodPut, "/operator/merchants/1", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.SetCaptainState(w, httptest.NewRequest(http.MethodPut, "/operator/captains/1", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
}
