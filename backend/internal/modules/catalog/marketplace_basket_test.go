package catalog

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestBasketComparisonInput(t *testing.T) {
	for _, tc := range []struct {
		body  string
		valid bool
	}{
		{`{"items":[{"itemId":1,"quantity":2}]}`, true},
		{`{"items":[{"itemId":1,"quantity":2}],"afterStoreId":7}`, true},
		{`{"items":[{"itemId":1,"quantity":2}],"afterStoreId":0}`, false},
		{`{"items":[{"itemId":1,"quantity":2,"quantity":3}]}`, false},
		{`{"items":[{"itemId":1,"quantity":2},{"itemId":1,"quantity":1}]}`, false},
		{`{"items":[{"itemId":1,"quantity":1.0}]}`, false},
		{`{"items":[],"extra":1}`, false},
	} {
		r := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tc.body))
		r.Header.Set("Content-Type", "application/json")
		_, ok := decodeBasketComparison(r)
		if ok != tc.valid {
			t.Errorf("%s: got %v", tc.body, ok)
		}
	}
}

func TestBasketComparisonSnapshot(t *testing.T) {
	input := httpapi.BasketComparisonInput{Items: []httpapi.BudgetPreviewLine{{ItemId: 1, Quantity: 3}}}
	original := httpapi.PublicCatalogItem{Id: 1, StoreId: 7, Unit: "قطعة", Currency: "YER", PriceMinor: 500, StockQty: 5}
	target := httpapi.PublicCatalogItem{Id: 2, StoreId: 8, Unit: "قطعة", Currency: "YER", PriceMinor: 400, StockQty: 5}
	snapshot := basketComparisonSnapshot{Source: []httpapi.PublicCatalogItem{original}}
	snapshot.Matches = append(snapshot.Matches, struct {
		StoreID   int64  `json:"storeId"`
		StoreName string `json:"storeName"`
		Items     []struct {
			SourceID int64                     `json:"sourceId"`
			Offer    httpapi.PublicCatalogItem `json:"offer"`
		} `json:"items"`
	}{StoreID: 8, StoreName: "متجر ثان"})
	snapshot.Matches[0].Items = append(snapshot.Matches[0].Items, struct {
		SourceID int64                     `json:"sourceId"`
		Offer    httpapi.PublicCatalogItem `json:"offer"`
	}{SourceID: 1, Offer: target})
	out, ok := compareBasketSnapshot(7, 0, input, snapshot)
	if !ok || out.SourceSubtotalMinor != 1500 || len(out.Stores) != 1 || out.Stores[0].SubtotalMinor != 1200 {
		t.Fatalf("%+v %v", out, ok)
	}
	snapshot.Matches[0].Items[0].Offer.StockQty = 2
	out, ok = compareBasketSnapshot(7, 0, input, snapshot)
	if !ok || len(out.Stores) != 0 {
		t.Fatalf("insufficient stock: %+v %v", out, ok)
	}
	snapshot.Matches[0].Items[0].Offer.Currency = "USD"
	if _, ok = compareBasketSnapshot(7, 0, input, snapshot); ok {
		t.Fatal("mixed currency accepted")
	}
	snapshot.Matches[0].Items[0].Offer = target
	snapshot.Matches[0].Items[0].Offer.Unit = "صندوق"
	if _, ok = compareBasketSnapshot(7, 0, input, snapshot); ok {
		t.Fatal("different sale unit accepted")
	}
	snapshot.Matches[0].Items[0].Offer = target
	snapshot.Source[0].PriceMinor = maxBudgetMinor
	if _, ok = compareBasketSnapshot(7, 0, input, snapshot); ok {
		t.Fatal("overflow accepted")
	}
}
