package catalog

import (
	"context"
	"encoding/json"
	"github.com/jackc/pgx/v5"
	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestRankOffersArabicAndDeterministic(t *testing.T) {
	items := []httpapi.PublicCatalogItem{
		{Id: 3, Title: "أرز أبيض", Unit: "كيلو"},
		{Id: 2, Title: "كيس أرز", Unit: "كيلو"},
		{Id: 1, Title: "أرز", Unit: "كيس"},
	}
	for _, tc := range []struct {
		query string
		ids   []int64
	}{
		{"ارز", []int64{1, 3, 2}},
		{"أَرْز أبيض", []int64{3}},
		{"كيلو", []int64{2, 3}},
		{"٣", []int64{3}},
		{"۳", []int64{3}},
		{"ـَ", []int64{}},
		{"غير موجود", []int64{}},
		{" ", []int64{3, 2, 1}},
	} {
		got := rankOffers(items, tc.query)
		ids := make([]int64, 0, len(got))
		for _, v := range got {
			ids = append(ids, v.Id)
		}
		if !reflect.DeepEqual(ids, tc.ids) {
			t.Errorf("%q: got %v want %v", tc.query, ids, tc.ids)
		}
	}
	if items[0].Id != 3 || items[1].Id != 2 {
		t.Fatal("search mutated input")
	}
}

func TestPublicOfferSearchRejectsInvalidQueries(t *testing.T) {
	a := New(nil, nil, nil, func(context.Context, int64) (bool, error) { return true, nil })
	for _, q := range []string{"q=a&q=b", "q=" + strings.Repeat("x", 121), "q=%FF", "includePickupStock=true&includePickupStock=false"} {
		w := httptest.NewRecorder()
		a.ListPublicStoreItems(w, httptest.NewRequest(http.MethodGet, "/public/stores/42/items?"+q, nil), 42, httpapi.ListPublicStoreItemsParams{})
		if w.Code != 400 {
			t.Errorf("%q: got %d", q, w.Code)
		}
	}
}

type searchReadback struct {
	catalogqueries.DBTX
	raw []byte
}

func (r searchReadback) QueryRow(context.Context, string, ...any) pgx.Row { return r }
func (r searchReadback) Scan(dest ...any) error                           { *(dest[0].(*[]byte)) = r.raw; return nil }

func TestPublicOfferSearchRanksAuthorizedPickupReadback(t *testing.T) {
	raw := []byte(`[{"id":2,"storeId":42,"title":"كيس أرز","unit":"كيلو","priceMinor":200,"currency":"YER","stockQty":2,"centralStockQty":2,"pickupStock":[]},{"id":1,"storeId":42,"title":"أرز","unit":"كيلو","priceMinor":100,"currency":"YER","stockQty":1,"centralStockQty":1,"pickupStock":[]}]`)
	a := Catalog{queries: catalogqueries.New(searchReadback{raw: raw}), isPublishedStore: func(context.Context, int64) (bool, error) { return true, nil }}
	w := httptest.NewRecorder()
	r := httptest.NewRequest(http.MethodGet, "/public/stores/42/items?includePickupStock=true&q=ارز", nil)
	yes := true
	a.ListPublicStoreItems(w, r, 42, httpapi.ListPublicStoreItemsParams{IncludePickupStock: &yes})
	var rows []httpapi.PublicCatalogItem
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &rows) != nil || len(rows) != 2 || rows[0].Id != 1 || rows[1].Id != 2 || rows[0].CentralStockQty == nil {
		t.Fatalf("unexpected response %d %s", w.Code, w.Body.String())
	}
}

func TestCatalogStockAttentionUsesCurrentOwnerStock(t *testing.T) {
	for _, tc := range []struct {
		quantity  int32
		available bool
		want      string
	}{
		{0, true, "empty"}, {1, true, "low"}, {3, true, "low"}, {4, true, ""}, {0, false, ""}, {2, false, ""},
	} {
		item := catalogItemFromOwner(1, 2, "أرز", "كيلو", 100, "YER", tc.quantity, tc.available, 1)
		got := ""
		if item.StockAttention != nil {
			got = string(*item.StockAttention)
		}
		if got != tc.want {
			t.Errorf("stock %d available %v: got %q want %q", tc.quantity, tc.available, got, tc.want)
		}
	}
}
