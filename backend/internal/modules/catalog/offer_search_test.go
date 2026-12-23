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
		{"ا\u0654رز", []int64{1, 3, 2}},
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

func TestRankOffersCanonicalArabicTitles(t *testing.T) {
	items := []httpapi.PublicCatalogItem{{Id: 1, Title: "ا\u0654رز", Unit: "كيلو"}}
	if got := rankOffers(items, "أرز"); len(got) != 1 || got[0].Title != items[0].Title {
		t.Fatalf("canonical search changed or missed the stored title: %+v", got)
	}
}

func TestRankOffersManagedCategory(t *testing.T) {
	items := []httpapi.PublicCatalogItem{
		{Id: 1, Title: "منتج", Unit: "قطعة", Category: &httpapi.PublicProductCategory{
			Id: 7, NameAr: "ألبان", NameEn: "Dairy", Aliases: []string{"حليب"},
		}},
		{Id: 2, Title: "خبز", Unit: "قطعة"},
	}
	for _, query := range []string{"البان", "DAIRY", "حليب", "منتج حليب"} {
		got := rankOffers(items, query)
		if len(got) != 1 || got[0].Id != 1 {
			t.Errorf("%q: got %v", query, got)
		}
	}
	if got := rankOffers(items, "خبز حليب"); len(got) != 0 {
		t.Fatalf("unrelated category matched: %v", got)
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

type gtinReadback struct {
	searchReadback
	statement string
	args      []any
}

func (r *gtinReadback) QueryRow(ctx context.Context, statement string, args ...any) pgx.Row {
	r.statement, r.args = statement, args
	if strings.Contains(statement, "public_central_catalogue") {
		return searchReadback{raw: []byte(`[{"id":12345678901231,"storeId":42,"title":"منتج","unit":"قطعة","priceMinor":100,"currency":"YER","stockQty":2}]`)}
	}
	return r.searchReadback
}

func TestPublicGTINFallsBackToExistingItemNumber(t *testing.T) {
	db := &gtinReadback{searchReadback: searchReadback{raw: []byte("[]")}}
	a := Catalog{queries: catalogqueries.New(db), isPublishedStore: func(context.Context, int64) (bool, error) { return true, nil }}
	w := httptest.NewRecorder()
	r := httptest.NewRequest(http.MethodGet, "/public/stores/42/items?q=12345678901231", nil)
	a.ListPublicStoreItems(w, r, 42, httpapi.ListPublicStoreItemsParams{})
	var items []httpapi.PublicCatalogItem
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &items) != nil || len(items) != 1 || items[0].Id != 12345678901231 {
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
