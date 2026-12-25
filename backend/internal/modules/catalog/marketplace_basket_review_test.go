package catalog

import (
	"encoding/json"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestMarketplaceBasketReviewSeparatesPartialAndCompleteTotals(t *testing.T) {
	raw := `{
	 "source":[
	  {"id":1,"storeId":7,"title":"A","unit":"piece","priceMinor":100,"currency":"YER","stockQty":10},
	  {"id":2,"storeId":7,"title":"B","unit":"piece","priceMinor":200,"currency":"YER","stockQty":10},
	  {"id":3,"storeId":7,"title":"C","unit":"piece","priceMinor":300,"currency":"YER","stockQty":10},
	  {"id":4,"storeId":7,"title":"D","unit":"piece","priceMinor":400,"currency":"YER","stockQty":10},
	  {"id":5,"storeId":7,"title":"E","unit":"piece","priceMinor":500,"currency":"YER","stockQty":10},
	  {"id":6,"storeId":7,"title":"F","unit":"piece","priceMinor":600,"currency":"YER","stockQty":10}],
	 "unidentifiedSourceIds":[6],"nextAfter":null,"matches":[{"storeId":8,"storeName":"Other","items":[
	  {"sourceId":1,"status":"matched","offer":{"id":11,"storeId":8,"title":"A","unit":"piece","priceMinor":80,"currency":"YER","stockQty":4}},
	  {"sourceId":2,"status":"matched","offer":{"id":12,"storeId":8,"title":"B","unit":"box","priceMinor":150,"currency":"YER","stockQty":4}},
	  {"sourceId":3,"status":"matched","offer":{"id":13,"storeId":8,"title":"C","unit":"piece","priceMinor":250,"currency":"YER","stockQty":1}},
	  {"sourceId":4,"status":"missing","offer":null},
	  {"sourceId":5,"status":"ambiguous","offer":null},
	  {"sourceId":6,"status":"unidentified","offer":null}]}]}`
	var snapshot basketReviewSnapshot
	if err := json.Unmarshal([]byte(raw), &snapshot); err != nil {
		t.Fatal(err)
	}
	input := httpapi.BasketComparisonInput{}
	for id := int64(1); id <= 6; id++ {
		input.Items = append(input.Items, httpapi.BudgetPreviewLine{ItemId: id, Quantity: 2})
	}
	got, status := reviewMarketplaceBasket(7, 0, input, snapshot)
	if status != 200 || got.SourceSubtotalMinor != 4200 || len(got.Stores) != 1 {
		t.Fatalf("unexpected result: %+v, %d", got, status)
	}
	store := got.Stores[0]
	if store.SubtotalMinor != nil || store.MatchedSubtotalMinor == nil || *store.MatchedSubtotalMinor != 160 {
		t.Fatalf("partial total treated as complete: %+v", store)
	}
	want := []httpapi.MarketplaceBasketReviewLineStatus{"matched", "incompatible", "insufficient", "missing", "ambiguous", "unidentified"}
	for i, line := range store.Items {
		if line.Status != want[i] {
			t.Fatalf("line %d: %s", i, line.Status)
		}
	}
	snapshot.Matches[0].Items[0].Offer.StoreId = 9
	if _, status = reviewMarketplaceBasket(7, 0, input, snapshot); status != 503 {
		t.Fatal("accepted a foreign offer")
	}
}

func TestMarketplaceBasketReviewPreservesZeroAndRejectsInvalidEvidence(t *testing.T) {
	raw := `{"source":[{"id":1,"storeId":7,"title":"A","unit":"piece","priceMinor":0,"currency":"YER","stockQty":2}],
	 "unidentifiedSourceIds":[],"nextAfter":null,"matches":[{"storeId":8,"storeName":"Other","items":[
	 {"sourceId":1,"status":"matched","offer":{"id":2,"storeId":8,"title":"A","unit":"piece","priceMinor":0,"currency":"YER","stockQty":2}}]}]}`
	var snapshot basketReviewSnapshot
	if err := json.Unmarshal([]byte(raw), &snapshot); err != nil {
		t.Fatal(err)
	}
	input := httpapi.BasketComparisonInput{Items: []httpapi.BudgetPreviewLine{{ItemId: 1, Quantity: 2}}}
	got, status := reviewMarketplaceBasket(7, 0, input, snapshot)
	if status != 200 || got.Stores[0].SubtotalMinor == nil || *got.Stores[0].SubtotalMinor != 0 {
		t.Fatalf("zero-price offer lost: %+v %d", got, status)
	}
	snapshot.Unidentified = []int64{1}
	if _, status = reviewMarketplaceBasket(7, 0, input, snapshot); status != 503 {
		t.Fatal("accepted contradictory identity evidence")
	}
	snapshot.Unidentified = nil
	if _, status = reviewMarketplaceBasket(7, 0, input, snapshot); status != 503 {
		t.Fatal("accepted missing source identity evidence")
	}
	snapshot.Unidentified = []int64{}
	snapshot.Source[0].StockQty = 1
	if _, status = reviewMarketplaceBasket(7, 0, input, snapshot); status != 409 {
		t.Fatal("accepted a stale source quantity")
	}
}
