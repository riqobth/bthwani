package catalog

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestPrivateItemImageRejectsMalformedRequests(t *testing.T) {
	a := Catalog{requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return uuid.New(), true }}
	for _, body := range []string{
		`{}`,
		`{"expected":"","base64":"","rightsReference":"","rightsConfirmed":null}`,
		`{"expected":"","base64":"","rightsReference":"","rightsConfirmed":false,"extra":1}`,
		`{"expected":"bad","base64":"","rightsReference":"","rightsConfirmed":false}`,
		`{"expected":"","base64":"AAAA","rightsReference":"owner","rightsConfirmed":true}`,
	} {
		r := httptest.NewRequest(http.MethodPut, "/stores/1/catalogue/items/2/image", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		a.SetStorePrivateItemImage(w, r, 1, 2)
		if w.Code != http.StatusBadRequest {
			t.Errorf("body %q: got %d", body, w.Code)
		}
	}
}

func TestPrivateItemImageRequiresIdentity(t *testing.T) {
	a := Catalog{requireLinkedSubject: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
		w.WriteHeader(http.StatusUnauthorized)
		return uuid.Nil, false
	}}
	w := httptest.NewRecorder()
	a.GetStorePrivateItemImage(w, httptest.NewRequest(http.MethodGet, "/stores/1/catalogue/items/2/image", nil), 1, 2)
	if w.Code != http.StatusUnauthorized {
		t.Fatalf("got %d", w.Code)
	}
}
