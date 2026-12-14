package main

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestIdentityBoundaryGuards(t *testing.T) {
	a := api{identityURL: "http://127.0.0.1:1", client: &http.Client{}}

	for _, tc := range []struct {
		method string
		path   string
		call   func(http.ResponseWriter, *http.Request)
	}{
		{http.MethodGet, "/me", a.GetMe},
		{http.MethodPost, "/me/register", a.RegisterPerson},
		{http.MethodPost, "/me/merchant-application", a.ApplyMerchant},
		{http.MethodPost, "/me/captain-application", a.ApplyCaptain},
	} {
		w := httptest.NewRecorder()
		tc.call(w, httptest.NewRequest(tc.method, tc.path, nil))
		assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
	}
}
