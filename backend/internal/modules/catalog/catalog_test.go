package catalog

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDecodeUpdateCatalogItemRejectsZeroPrice(t *testing.T) {
	if _, _, ok := decodeUpdateCatalogItem(bytes.NewBufferString(`{"priceMinor":0,"currency":"YER","available":true,"revision":"1"}`)); ok {
		t.Fatal("expected standalone priceMinor=0 to be rejected")
	}
	if _, _, ok := decodeUpdateCatalogItem(bytes.NewBufferString(`{"priceMinor":-5,"currency":"YER","available":true,"revision":"1"}`)); ok {
		t.Fatal("expected negative priceMinor to be rejected")
	}
	got, rev, ok := decodeUpdateCatalogItem(bytes.NewBufferString(`{"priceMinor":1,"currency":"YER","available":true,"revision":"2"}`))
	if !ok || got.PriceMinor != 1 || rev != 2 || got.Currency != "YER" || !got.Available {
		t.Fatalf("expected valid positive priceMinor=1 accepted, got (%+v, %d, %v)", got, rev, ok)
	}
}

func TestValidGTIN(t *testing.T) {
	if !validGTIN("00012345678905") {
		t.Fatal("expected valid GTIN-14 accepted")
	}
	for _, bad := range []string{
		"00000000000000",
		"1234567890123",
		"000123456789012",
		"0001234567890a",
		"00012345678906",
	} {
		t.Run(bad, func(t *testing.T) {
			if validGTIN(bad) {
				t.Fatalf("expected %q rejected", bad)
			}
		})
	}
}

func TestDecodeBudgetPreview(t *testing.T) {
	makeReq := func(body, ct string) *http.Request {
		req := httptest.NewRequest(http.MethodPost, "/stores/1/budget-preview", bytes.NewBufferString(body))
		if ct != "" {
			req.Header.Set("Content-Type", ct)
		}
		return req
	}

	got, ok := decodeBudgetPreview(makeReq(`{"currency":"YER","budgetMinor":5000,"items":[{"itemId":10,"quantity":2}]}`, "application/json"))
	if !ok || got.Currency != "YER" || got.BudgetMinor != 5000 || len(got.Items) != 1 || got.Items[0].ItemId != 10 || got.Items[0].Quantity != 2 {
		t.Fatalf("unexpected decoded input: (%+v, %v)", got, ok)
	}

	cases := []struct {
		name string
		body string
		ct   string
	}{
		{"wrong content type", `{"currency":"YER","budgetMinor":5000,"items":[{"itemId":10,"quantity":2}]}`, "text/plain"},
		{"duplicate item id", `{"currency":"YER","budgetMinor":5000,"items":[{"itemId":10,"quantity":1},{"itemId":10,"quantity":2}]}`, "application/json"},
		{"duplicate json key", `{"currency":"YER","currency":"USD","budgetMinor":5000,"items":[{"itemId":10,"quantity":1}]}`, "application/json"},
		{"invalid currency", `{"currency":"yer","budgetMinor":5000,"items":[{"itemId":10,"quantity":1}]}`, "application/json"},
		{"empty items", `{"currency":"YER","budgetMinor":5000,"items":[]}`, "application/json"},
		{"quantity over max", `{"currency":"YER","budgetMinor":5000,"items":[{"itemId":10,"quantity":10001}]}`, "application/json"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if _, ok := decodeBudgetPreview(makeReq(tc.body, tc.ct)); ok {
				t.Fatalf("expected invalid budget preview rejected for %s", tc.name)
			}
		})
	}
}

func TestBudgetPreview(t *testing.T) {
	input := httpapi.BudgetPreviewInput{
		Currency:    "YER",
		BudgetMinor: 1000,
		Items:       []httpapi.BudgetPreviewLine{{ItemId: 1, Quantity: 2}, {ItemId: 2, Quantity: 1}},
	}
	offers := []stockSnapshotOffer{
		{PublicCatalogItem: httpapi.PublicCatalogItem{Id: 1, StoreId: 7, Currency: "YER", PriceMinor: 400, Title: "A", Unit: "pc"}, StockQty: 5},
		{PublicCatalogItem: httpapi.PublicCatalogItem{Id: 2, StoreId: 7, Currency: "YER", PriceMinor: 350, Title: "B", Unit: "pc"}, StockQty: 2},
	}
	res, ok := budgetPreview(input, 7, offers)
	if !ok || res.SubtotalMinor != 1150 || res.RemainingMinor != -150 || len(res.Items) != 2 {
		t.Fatalf("unexpected preview: (%+v, %v)", res, ok)
	}

	if _, ok := budgetPreview(input, 8, offers); ok {
		t.Fatal("expected wrong store rejected")
	}
	badCurr := []stockSnapshotOffer{offers[0], {PublicCatalogItem: httpapi.PublicCatalogItem{Id: 2, StoreId: 7, Currency: "USD", PriceMinor: 350}, StockQty: 2}}
	if _, ok := budgetPreview(input, 7, badCurr); ok {
		t.Fatal("expected currency mismatch rejected")
	}
	lowStock := []stockSnapshotOffer{{PublicCatalogItem: httpapi.PublicCatalogItem{Id: 1, StoreId: 7, Currency: "YER", PriceMinor: 400}, StockQty: 1}, offers[1]}
	if _, ok := budgetPreview(input, 7, lowStock); ok {
		t.Fatal("expected quantity exceeding stock rejected")
	}
	overflowOffers := []stockSnapshotOffer{
		{PublicCatalogItem: httpapi.PublicCatalogItem{Id: 1, StoreId: 7, Currency: "YER", PriceMinor: maxBudgetMinor}, StockQty: 5},
		{PublicCatalogItem: httpapi.PublicCatalogItem{Id: 2, StoreId: 7, Currency: "YER", PriceMinor: 1}, StockQty: 2},
	}
	if _, ok := budgetPreview(input, 7, overflowOffers); ok {
		t.Fatal("expected overflow rejected")
	}
}
