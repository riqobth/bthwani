package catalog

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestAllergenDeclarationValidation(t *testing.T) {
	if !validAllergenDeclaration(nil) || !validAllergenDeclaration(&httpapi.AllergenDeclaration{Contains: []string{"حليب"}, MayContain: []string{}}) {
		t.Fatal("valid declaration rejected")
	}
	for _, d := range []*httpapi.AllergenDeclaration{
		{}, {Contains: []string{}, MayContain: []string{}},
		{Contains: []string{"Milk"}, MayContain: []string{"milk"}},
		{Contains: []string{" milk"}, MayContain: []string{}},
		{Contains: []string{strings.Repeat("x", 81)}, MayContain: []string{}},
		{Contains: []string{"a\nb"}, MayContain: []string{}},
	} {
		if validAllergenDeclaration(d) {
			t.Fatalf("invalid declaration accepted: %+v", d)
		}
	}
}

func TestSaveAllergensRejectsInvalidCommandsBeforeDatabase(t *testing.T) {
	a := Catalog{requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return uuid.New(), true }}
	key := "11111111-1111-4111-8111-111111111111"
	version := strings.Repeat("a", 64)
	for _, body := range []string{
		`{"requestId":"` + key + `","expectedRevision":null,"identityVersion":"` + version + `","declaration":null}`,
		`{"requestId":"` + key + `","expectedRevision":0,"identityVersion":"` + version + `","declaration":{"contains":[],"mayContain":[]}}`,
		`{"requestId":"` + key + `","expectedRevision":0,"identityVersion":"` + version + `","declaration":{"contains":["Milk"],"mayContain":["milk"]}}`,
		`{"requestId":"` + key + `","expectedRevision":0,"identityVersion":"` + version + `","declaration":null,"declaration":null}`,
		`{"requestId":"` + key + `","expectedRevision":0,"identityVersion":"` + version + `","declaration":{"contains":["Milk"],"mayContain":[],"extra":true}}`,
	} {
		r := httptest.NewRequest(http.MethodPut, "/stores/2/items/12/allergens", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		a.SaveStoreOfferAllergens(w, r, 2, 12, httpapi.SaveStoreOfferAllergensParams{})
		if w.Code != 400 {
			t.Fatalf("expected 400, got %d for %s", w.Code, body)
		}
	}
}
