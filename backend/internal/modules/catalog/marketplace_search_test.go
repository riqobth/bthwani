package catalog

import (
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"

	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestMarketplaceSearchDelegatesRankingAndPageToCatalogue(t *testing.T) {
	db := &gtinReadback{searchReadback: searchReadback{raw: []byte(`[{"id":8,"storeId":101,"title":"أرز","unit":"كيلو","priceMinor":100,"currency":"YER","stockQty":1}]`)}}
	a := Catalog{queries: catalogqueries.New(db)}
	offset := int64(24)
	w := httptest.NewRecorder()
	r := httptest.NewRequest(http.MethodGet, "/public/marketplace-offers?q=ارز&offset=24", nil)
	a.SearchMarketplaceOffers(w, r, httpapi.SearchMarketplaceOffersParams{Q: " ارز ", Offset: &offset})
	if w.Code != 200 || !strings.Contains(w.Body.String(), `"storeId":101`) ||
		!strings.Contains(db.statement, "catalog.marketplace_search_offers") || !reflect.DeepEqual(db.args, []any{"ارز", offset}) {
		t.Fatalf("unexpected catalogue read: %d %s %v", w.Code, w.Body.String(), db.args)
	}
}

func TestMarketplaceSearchRejectsInvalidParameters(t *testing.T) {
	a := Catalog{}
	for _, tc := range []struct {
		url, query string
		offset     int64
	}{
		{"q=a&q=b", "a", 0}, {"q=a&offset=0&offset=24", "a", 0}, {"q=", "", 0},
		{"q=%FF", "\xff", 0}, {"q=%00", "\x00", 0}, {"q=a", strings.Repeat("أ", 121), 0},
		{"q=a&offset=-1", "a", -1}, {"q=a&offset=1001", "a", 1001},
	} {
		w := httptest.NewRecorder()
		r := httptest.NewRequest(http.MethodGet, "/public/marketplace-offers?"+tc.url, nil)
		a.SearchMarketplaceOffers(w, r, httpapi.SearchMarketplaceOffersParams{Q: tc.query, Offset: &tc.offset})
		if w.Code != 400 {
			t.Errorf("%q: status %d", tc.url, w.Code)
		}
	}
}
