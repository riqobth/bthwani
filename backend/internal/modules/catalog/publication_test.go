package catalog

import (
	"context"
	"errors"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestPublicCatalogStopsAtPublicationBoundary(t *testing.T) {
	for _, tc := range []struct {
		name   string
		err    error
		status int
	}{
		{"unpublished", nil, http.StatusNotFound},
		{"owner unavailable", errors.New("fixture unavailable"), http.StatusServiceUnavailable},
	} {
		t.Run(tc.name, func(t *testing.T) {
			calls := 0
			a := New(nil, nil, nil, func(_ context.Context, id int64) (bool, error) {
				calls++
				if id != 42 {
					t.Fatalf("wrong Store id: %d", id)
				}
				return false, tc.err
			})
			w := httptest.NewRecorder()
			a.ListPublicStoreItems(w, httptest.NewRequest(http.MethodGet, "/public/stores/42/items", nil), 42, httpapi.ListPublicStoreItemsParams{})
			if w.Code != tc.status || calls != 1 {
				t.Fatalf("publication boundary status=%d calls=%d", w.Code, calls)
			}
		})
	}
}
