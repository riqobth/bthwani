package main

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestRetiredEnterpriseRoutesAreAbsent(t *testing.T) {
	routes := httpapi.Handler(newAPI(nil, "", &http.Client{}))
	for _, target := range []struct{ method, path string }{
		{http.MethodGet, "/logistics/service-policies"},
		{http.MethodPost, "/logistics/service-requests"},
		{http.MethodGet, "/logistics/service-requests/1"},
		{http.MethodPut, "/operator/logistics/service-policies"},
		{http.MethodPost, "/operator/logistics/service-requests/1/quote"},
		{http.MethodPost, "/operator/logistics/service-requests/1/execution"},
		{http.MethodPost, "/logistics/service-requests/1/correspondence/messages"},
	} {
		t.Run(target.method+" "+target.path, func(t *testing.T) {
			response := httptest.NewRecorder()
			routes.ServeHTTP(response, httptest.NewRequest(target.method, target.path, nil))
			if response.Code != http.StatusNotFound {
				t.Fatalf("got %d, want 404", response.Code)
			}
		})
	}
}
