package catalog

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestSharedCatalogueReviewRejectsInvalidRequests(t *testing.T) {
	a := Catalog{requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return uuid.New(), true }}
	valid := `{"title":"Milk","brand":"","label":"1L","gtin":"","excluded":0}`
	for _, body := range []string{
		"", `{}`, strings.Replace(valid, `"title":"Milk"`, `"title":""`, 1),
		strings.Replace(valid, `"brand":""`, `"brand":null`, 1),
		strings.Replace(valid, `"gtin":""`, `"gtin":"123"`, 1),
		strings.Replace(valid, `"excluded":0`, `"excluded":-1`, 1),
		strings.Replace(valid, `"excluded":0`, `"excluded":0.5`, 1),
		strings.Replace(valid, `"excluded":0`, `"excluded":0,"extra":true`, 1),
		strings.Replace(valid, `"title":"Milk"`, `"title":" Milk"`, 1),
	} {
		r := httptest.NewRequest(http.MethodPost, "/operator/catalogue/review", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		a.ReviewOperatorSharedCatalogue(w, r)
		if w.Code != http.StatusBadRequest {
			t.Errorf("body %q: got %d", body, w.Code)
		}
	}
}

func TestSharedCatalogueReviewRequiresLinkedSubject(t *testing.T) {
	a := Catalog{requireLinkedSubject: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
		w.WriteHeader(http.StatusUnauthorized)
		return uuid.Nil, false
	}}
	w := httptest.NewRecorder()
	a.ReviewOperatorSharedCatalogue(w, httptest.NewRequest(http.MethodPost, "/operator/catalogue/review", nil))
	if w.Code != http.StatusUnauthorized {
		t.Fatalf("got %d", w.Code)
	}
}
