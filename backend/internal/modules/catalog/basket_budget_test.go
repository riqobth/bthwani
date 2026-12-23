package catalog

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"

	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestBudgetPreviewUsesCurrentPricesAndExactArithmetic(t *testing.T) {
	offers := []httpapi.PublicCatalogItem{
		{Id: 1, StoreId: 7, Title: "أرز", Unit: "كيلو", PriceMinor: 250, Currency: "YER", StockQty: 4},
		{Id: 2, StoreId: 7, Title: "خبز", Unit: "رغيف", PriceMinor: 0, Currency: "YER", StockQty: 2},
	}
	input := httpapi.BudgetPreviewInput{Currency: "YER", BudgetMinor: 600, Items: []httpapi.BudgetPreviewLine{{ItemId: 1, Quantity: 3}, {ItemId: 2, Quantity: 1}}}
	got, ok := budgetPreview(input, 7, offers)
	if !ok || got.SubtotalMinor != 750 || got.RemainingMinor != -150 || len(got.Items) != 2 || got.Items[0].PriceMinor != 250 {
		t.Fatalf("unexpected preview %+v %v", got, ok)
	}
	input.BudgetMinor = 1000
	got, ok = budgetPreview(input, 7, offers)
	if !ok || got.RemainingMinor != 250 {
		t.Fatalf("unexpected balance %+v", got)
	}
	for _, bad := range []httpapi.BudgetPreviewInput{
		{Currency: "USD", BudgetMinor: 600, Items: input.Items},
		{Currency: "YER", BudgetMinor: 600, Items: []httpapi.BudgetPreviewLine{{ItemId: 1, Quantity: 5}}},
		{Currency: "YER", BudgetMinor: 600, Items: []httpapi.BudgetPreviewLine{{ItemId: 99, Quantity: 1}}},
	} {
		if _, ok := budgetPreview(bad, 7, offers); ok {
			t.Errorf("accepted %+v", bad)
		}
	}
	offers[0].PriceMinor = maxBudgetMinor
	if _, ok := budgetPreview(input, 7, offers); ok {
		t.Fatal("overflow accepted")
	}
	if _, ok := budgetPreview(input, 8, offers); ok {
		t.Fatal("foreign store accepted")
	}
}

func TestBudgetPreviewRejectsInvalidRequestsAndUnpublishedStores(t *testing.T) {
	valid := `{"currency":"YER","budgetMinor":1000,"items":[{"itemId":1,"quantity":2}]}`
	a := New(nil, nil, nil, func(context.Context, int64) (bool, error) { return false, nil })
	for _, tc := range []struct {
		body   string
		status int
	}{
		{valid, 404},
		{`{"currency":"YER","budgetMinor":-1,"items":[]}`, 400},
		{`{"currency":"YER","budgetMinor":1.0,"items":[{"itemId":1,"quantity":1}]}`, 400},
		{`{"currency":"YER","budgetMinor":1,"items":[{"itemId":1,"quantity":1,"quantity":2}]}`, 400},
		{`{"currency":"YER","budgetMinor":1,"items":[{"itemId":1,"quantity":1},{"itemId":1,"quantity":2}]}`, 400},
		{`{"currency":"YER","budgetMinor":1,"items":[{"itemId":1,"quantity":0}]}`, 400},
		{`{"currency":"YER","budgetMinor":1,"items":[],"extra":1}`, 400},
	} {
		r := httptest.NewRequest(http.MethodPost, "/public/stores/7/basket-budget-preview", strings.NewReader(tc.body))
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		a.PreviewStoreBasketBudget(w, r, 7)
		if w.Code != tc.status {
			t.Errorf("%s: got %d want %d", tc.body, w.Code, tc.status)
		}
	}
}

func TestBudgetPreviewReadsPublishedCatalogue(t *testing.T) {
	raw := []byte(`[{"id":1,"storeId":7,"title":"أرز","unit":"كيلو","priceMinor":250,"currency":"YER","stockQty":4}]`)
	db := &gtinReadback{searchReadback: searchReadback{raw: raw}}
	a := Catalog{queries: catalogqueries.New(db), isPublishedStore: func(context.Context, int64) (bool, error) { return true, nil }}
	r := httptest.NewRequest(http.MethodPost, "/public/stores/7/basket-budget-preview", strings.NewReader(`{"currency":"YER","budgetMinor":600,"items":[{"itemId":1,"quantity":2}]}`))
	r.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	a.PreviewStoreBasketBudget(w, r, 7)
	var result httpapi.BudgetPreview
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &result) != nil || result.SubtotalMinor != 500 || result.RemainingMinor != 100 {
		t.Fatalf("%d %s", w.Code, w.Body.String())
	}
	if !strings.Contains(db.statement, "catalog.public_catalogue_lookup") || !reflect.DeepEqual(db.args, []any{int64(7), []int64{1}}) {
		t.Fatalf("preview must read only requested public offers: %s %v", db.statement, db.args)
	}
}
