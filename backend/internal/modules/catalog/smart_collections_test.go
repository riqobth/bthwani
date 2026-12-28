package catalog

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestGetStoreSmartCollectionValidation(t *testing.T) {
	c := Catalog{}

	// Invalid collection key -> 400.
	req := httptest.NewRequest(http.MethodGet, "/stores/1/smart-collections/invalid", nil)
	rec := httptest.NewRecorder()
	c.GetStoreSmartCollection(rec, req, 1, httpapi.SmartCollectionKey("invalid"), httpapi.GetStoreSmartCollectionParams{})
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for invalid collection key, got %d", rec.Code)
	}

	// Limit out of bounds -> 400.
	badLimit := int32(25)
	req = httptest.NewRequest(http.MethodGet, "/stores/1/smart-collections/newest?limit=25", nil)
	rec = httptest.NewRecorder()
	c.GetStoreSmartCollection(rec, req, 1, httpapi.Newest, httpapi.GetStoreSmartCollectionParams{Limit: &badLimit})
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for limit > 24, got %d", rec.Code)
	}

	// Invalid store ID -> 400.
	req = httptest.NewRequest(http.MethodGet, "/stores/0/smart-collections/newest", nil)
	rec = httptest.NewRecorder()
	c.GetStoreSmartCollection(rec, req, 0, httpapi.Newest, httpapi.GetStoreSmartCollectionParams{})
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for invalid store ID, got %d", rec.Code)
	}
}
