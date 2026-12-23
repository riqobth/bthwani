package catalog

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestPublicItemIDs(t *testing.T) {
	for _, value := range []string{"1", "11,14", "9007199254740991"} {
		if _, ok := publicItemIDs(value); !ok {
			t.Errorf("rejected %q", value)
		}
	}
	for _, value := range []string{"", "0", "-1", "01", "+1", "1,1", "1,", "1, 2", "9007199254740992", strings.Repeat("1,", 50) + "2"} {
		if _, ok := publicItemIDs(value); ok {
			t.Errorf("accepted %q", value)
		}
	}
}

func TestPublicCatalogueLookupBoundary(t *testing.T) {
	yes := true
	after := int64(1)
	for _, tc := range []struct {
		query     string
		params    httpapi.ListPublicStoreItemsParams
		published bool
		status    int
	}{
		{"itemIds=1", httpapi.ListPublicStoreItemsParams{IncludePickupStock: &yes}, false, 404},
		{"itemIds=1", httpapi.ListPublicStoreItemsParams{}, true, 400},
		{"itemIds=1&itemIds=2", httpapi.ListPublicStoreItemsParams{IncludePickupStock: &yes}, true, 400},
		{"itemIds=1&q=rice", httpapi.ListPublicStoreItemsParams{IncludePickupStock: &yes}, true, 400},
		{"itemIds=1&afterId=1", httpapi.ListPublicStoreItemsParams{IncludePickupStock: &yes, AfterId: &after}, true, 400},
		{"itemIds=1,1", httpapi.ListPublicStoreItemsParams{IncludePickupStock: &yes}, true, 400},
	} {
		db := &gtinReadback{searchReadback: searchReadback{raw: []byte("[]")}}
		a := Catalog{queries: catalogqueries.New(db), isPublishedStore: func(context.Context, int64) (bool, error) { return tc.published, nil }}
		w := httptest.NewRecorder()
		a.ListPublicStoreItems(w, httptest.NewRequest(http.MethodGet, "/public/stores/42/items?"+tc.query, nil), 42, tc.params)
		if w.Code != tc.status || db.statement != "" {
			t.Errorf("%s: status %d, query %q", tc.query, w.Code, db.statement)
		}
	}
}
