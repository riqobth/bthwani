package catalog

import (
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"

	queries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestScopedPublicImages(t *testing.T) {
	db := &gtinReadback{searchReadback: searchReadback{raw: []byte("[]")}}
	a := Catalog{queries: queries.New(db)}
	ids := "8,9"
	w := httptest.NewRecorder()
	a.ListPublicCatalogImages(w, httptest.NewRequest(http.MethodGet, "/public/stores/7/item-images?itemIds=8,9", nil), 7,
		httpapi.ListPublicCatalogImagesParams{ItemIds: &ids})
	if w.Code != 200 || !strings.Contains(db.statement, "catalog.public_item_images_for") ||
		!reflect.DeepEqual(db.args, []any{int64(7), []int64{8, 9}}) {
		t.Fatalf("unexpected image read %d %s %v", w.Code, db.statement, db.args)
	}
	for _, bad := range []string{"", "0", "08", "8,8", "8,-1", "9007199254740992", strings.Repeat("8,", 24) + "9"} {
		w = httptest.NewRecorder()
		a.ListPublicCatalogImages(w, httptest.NewRequest(http.MethodGet, "/public/stores/7/item-images", nil), 7,
			httpapi.ListPublicCatalogImagesParams{ItemIds: &bad})
		if w.Code != 400 {
			t.Errorf("accepted %q with status %d", bad, w.Code)
		}
	}
}
