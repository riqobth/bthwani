package catalog

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"
	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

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

type gtinReadback struct {
	searchReadback
	statement string
	args      []any
	barcode   []byte
	optionIDs []int64
	optionErr error
}

func (r *gtinReadback) QueryRow(_ context.Context, statement string, args ...any) pgx.Row {
	if strings.Contains(statement, "public_offer_option_ids") {
		return optionReadback{ids: r.optionIDs, err: r.optionErr}
	}
	r.statement, r.args = statement, args
	if r.barcode != nil && strings.Contains(statement, "public_gtin_catalogue") {
		return searchReadback{raw: r.barcode}
	}
	return r.searchReadback
}

type optionReadback struct {
	ids []int64
	err error
}

func (r optionReadback) Scan(dest ...any) error {
	if r.err != nil {
		return r.err
	}
	*(dest[0].(*[]int64)) = r.ids
	return nil
}

func TestPublicCatalogueAdvertisesOnlyAvailableOptions(t *testing.T) {
	raw := []byte(`[{"id":1,"storeId":42,"title":"حليب","unit":"عبوة","priceMinor":100,"currency":"YER","stockQty":2},{"id":2,"storeId":42,"title":"خبز","unit":"قطعة","priceMinor":200,"currency":"YER","stockQty":3}]`)
	db := &gtinReadback{searchReadback: searchReadback{raw: raw}, optionIDs: []int64{1}}
	a := Catalog{queries: catalogqueries.New(db), isPublishedStore: func(context.Context, int64) (bool, error) { return true, nil }}
	w := httptest.NewRecorder()
	a.ListPublicStoreItems(w, httptest.NewRequest(http.MethodGet, "/public/stores/42/items", nil), 42, httpapi.ListPublicStoreItemsParams{})
	var items []httpapi.PublicCatalogItem
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &items) != nil || len(items) != 2 ||
		items[0].HasOptions == nil || !*items[0].HasOptions || items[1].HasOptions != nil {
		t.Fatalf("unexpected options: %d %s", w.Code, w.Body.String())
	}
	db.optionErr = context.DeadlineExceeded
	w = httptest.NewRecorder()
	a.ListPublicStoreItems(w, httptest.NewRequest(http.MethodGet, "/public/stores/42/items", nil), 42, httpapi.ListPublicStoreItemsParams{})
	if w.Code != 503 {
		t.Fatalf("option read failure: got %d", w.Code)
	}
}

func TestPublicGTINFallsBackToExistingItemNumber(t *testing.T) {
	db := &gtinReadback{
		barcode:        []byte("[]"),
		searchReadback: searchReadback{raw: []byte(`[{"id":12345678901231,"storeId":42,"title":"منتج","unit":"قطعة","priceMinor":100,"currency":"YER","stockQty":2}]`)},
	}
	a := Catalog{queries: catalogqueries.New(db), isPublishedStore: func(context.Context, int64) (bool, error) { return true, nil }}
	w := httptest.NewRecorder()
	r := httptest.NewRequest(http.MethodGet, "/public/stores/42/items?q=12345678901231", nil)
	a.ListPublicStoreItems(w, r, 42, httpapi.ListPublicStoreItemsParams{})
	var items []httpapi.PublicCatalogItem
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &items) != nil || len(items) != 1 || items[0].Id != 12345678901231 ||
		!strings.Contains(db.statement, "search_public_store_catalogue") {
		t.Fatalf("item-number fallback failed: %d %s", w.Code, w.Body.String())
	}
}

func TestPublicGTINDiscoveryUsesScopedRead(t *testing.T) {
	for _, query := range []string{"00000000000017", "٠٠٠٠٠٠٠٠٠٠٠٠١٧", "۰۰۰۰۰۰۰۰۰۰۰۰۱۷"} {
		db := &gtinReadback{searchReadback: searchReadback{raw: []byte("[]")}}
		a := Catalog{queries: catalogqueries.New(db), isPublishedStore: func(context.Context, int64) (bool, error) { return true, nil }}
		w := httptest.NewRecorder()
		r := httptest.NewRequest(http.MethodGet, "/public/stores/42/items?includePickupStock=true&q="+query, nil)
		yes := true
		a.ListPublicStoreItems(w, r, 42, httpapi.ListPublicStoreItemsParams{IncludePickupStock: &yes})
		if w.Code != 200 || strings.TrimSpace(w.Body.String()) != "[]" ||
			!strings.Contains(db.statement, "catalog.public_gtin_catalogue") ||
			!reflect.DeepEqual(db.args, []any{int64(42), "00000000000017", true}) {
			t.Fatalf("unexpected lookup for %q: %d %s %v", query, w.Code, db.statement, db.args)
		}
	}
	for _, query := range []string{"00000000000018", "123", "أرز", "00000000000017x"} {
		if _, ok := publicGTINQuery(query); ok {
			t.Errorf("accepted invalid barcode %q", query)
		}
	}
}

func TestPublicOfferSearchReturnsRankedPickupReadback(t *testing.T) {
	raw := []byte(`[{"id":1,"storeId":42,"title":"أرز","unit":"كيلو","priceMinor":100,"currency":"YER","stockQty":1,"centralStockQty":1,"pickupStock":[]},{"id":2,"storeId":42,"title":"كيس أرز","unit":"كيلو","priceMinor":200,"currency":"YER","stockQty":2,"centralStockQty":2,"pickupStock":[]}]`)
	db := &gtinReadback{searchReadback: searchReadback{raw: raw}}
	a := Catalog{queries: catalogqueries.New(db), isPublishedStore: func(context.Context, int64) (bool, error) { return true, nil }}
	w := httptest.NewRecorder()
	r := httptest.NewRequest(http.MethodGet, "/public/stores/42/items?includePickupStock=true&q=ارز", nil)
	yes := true
	a.ListPublicStoreItems(w, r, 42, httpapi.ListPublicStoreItemsParams{IncludePickupStock: &yes})
	var rows []httpapi.PublicCatalogItem
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &rows) != nil || len(rows) != 2 || rows[0].Id != 1 || rows[1].Id != 2 || rows[0].CentralStockQty == nil ||
		!strings.Contains(db.statement, "catalog.search_public_store_catalogue") || !reflect.DeepEqual(db.args, []any{int64(42), true, "ارز"}) {
		t.Fatalf("unexpected response %d %s %v", w.Code, w.Body.String(), db.args)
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

func TestPublicCataloguePage(t *testing.T) {
	db := &gtinReadback{searchReadback: searchReadback{raw: []byte("[]")}}
	a := Catalog{queries: catalogqueries.New(db), isPublishedStore: func(context.Context, int64) (bool, error) { return true, nil }}
	yes := true
	after := int64(24)
	w := httptest.NewRecorder()
	r := httptest.NewRequest(http.MethodGet, "/public/stores/42/items?includePickupStock=true&afterId=24", nil)
	a.ListPublicStoreItems(w, r, 42, httpapi.ListPublicStoreItemsParams{IncludePickupStock: &yes, AfterId: &after})
	if w.Code != 200 || !strings.Contains(db.statement, "catalog.public_catalogue_page") || !reflect.DeepEqual(db.args, []any{int64(42), int64(24)}) {
		t.Fatalf("unexpected page %d %s %v", w.Code, db.statement, db.args)
	}
	for _, params := range []httpapi.ListPublicStoreItemsParams{{AfterId: &after}, {AfterId: &after, IncludePickupStock: &yes}} {
		w = httptest.NewRecorder()
		r = httptest.NewRequest(http.MethodGet, "/public/stores/42/items?afterId=24&q=rice", nil)
		a.ListPublicStoreItems(w, r, 42, params)
		if w.Code != 400 {
			t.Fatalf("invalid page accepted: %d", w.Code)
		}
	}
}
