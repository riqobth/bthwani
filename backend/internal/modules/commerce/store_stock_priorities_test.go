package commerce

import (
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestStockPrioritiesUsesCurrentScopedDiscreteOffers(t *testing.T) {
	raw := []byte(`{
	 "performance":{"storeId":7,"days":7,"from":"2026-12-01T00:00:00Z","until":"2026-12-08T00:00:00Z",
	  "counts":{},"completedSales":[],"topItems":[
	   {"itemId":1,"title":"A","unit":"piece","quantity":9,"orderCount":9},
	   {"itemId":2,"title":"B","unit":"piece","quantity":7,"orderCount":7},
	   {"itemId":3,"title":"C","unit":"piece","quantity":6,"orderCount":6},
	   {"itemId":4,"title":"D","unit":"g","measurementKind":"mass","quantity":5,"orderCount":5},
	   {"itemId":5,"title":"Old","unit":"piece","quantity":4,"orderCount":4}]},
	 "stock":[{"id":1,"title":"A","unit":"piece","stockQty":2,"available":true},
	  {"id":2,"title":"B","unit":"piece","stockQty":0,"available":true},
	  {"id":3,"title":"C","unit":"piece","stockQty":0,"available":false},
	  {"id":4,"title":"D","unit":"g","stockQty":0,"available":true},
	  {"id":5,"title":"New","unit":"piece","stockQty":0,"available":true}]}
	`)
	got, valid, missing := stockPriorities(raw, 7, 7)
	if !valid || missing || len(got.Priorities) != 2 {
		t.Fatalf("unexpected result: %+v, valid %v, missing %v", got.Priorities, valid, missing)
	}
	if got.Priorities[0].ItemId != 2 || got.Priorities[0].Attention != httpapi.StoreStockPriorityAttentionEmpty ||
		got.Priorities[1].ItemId != 1 || got.Priorities[1].Attention != httpapi.StoreStockPriorityAttentionLow {
		t.Fatalf("unexpected order: %+v", got.Priorities)
	}
	if _, valid, _ := stockPriorities(raw, 8, 7); valid {
		t.Fatal("accepted a different Store")
	}
	if _, valid, _ := stockPriorities(raw, 7, 30); valid {
		t.Fatal("accepted a different period")
	}
}

func TestStockPrioritiesRejectsMalformedAndHandlesNoGrant(t *testing.T) {
	for _, raw := range []string{
		`not json`,
		`{"performance":{"storeId":7,"days":7,"from":"2026-12-01T00:00:00Z","until":"2026-12-08T00:00:00Z","topItems":[]},"stock":null}`,
	} {
		if _, valid, _ := stockPriorities([]byte(raw), 7, 7); valid {
			t.Fatalf("accepted malformed snapshot %s", raw)
		}
	}
	_, valid, missing := stockPriorities([]byte(`{"performance":null,"stock":[]}`), 7, 7)
	if !valid || !missing {
		t.Fatal("missing Store grant must remain unavailable")
	}
	// The reported period and the interval must each match the request.
	for _, raw := range []string{
		`{"performance":{"storeId":7,"days":30,"from":"2026-12-01T00:00:00Z","until":"2026-12-08T00:00:00Z","topItems":[]},"stock":[]}`,
		`{"performance":{"storeId":7,"days":7,"from":"2026-12-01T00:00:00Z","until":"2026-12-31T00:00:00Z","topItems":[]},"stock":[]}`,
	} {
		if _, valid, _ := stockPriorities([]byte(raw), 7, 7); valid {
			t.Fatal("accepted an inconsistent period")
		}
	}
}

func TestStockPrioritiesBreaksTiesByStockThenID(t *testing.T) {
	raw := []byte(`{
	 "performance":{"storeId":7,"days":7,"from":"2026-12-01T00:00:00Z","until":"2026-12-08T00:00:00Z",
	  "topItems":[
	   {"itemId":4,"title":"D","unit":"piece","orderCount":5},
	   {"itemId":3,"title":"C","unit":"piece","orderCount":5},
	   {"itemId":2,"title":"B","unit":"piece","orderCount":5},
	   {"itemId":1,"title":"A","unit":"piece","orderCount":5},
	   {"itemId":5,"title":"E","unit":"piece","orderCount":5}]},
	 "stock":[{"id":1,"title":"A","unit":"piece","stockQty":3,"available":true},
	  {"id":2,"title":"B","unit":"piece","stockQty":1,"available":true},
	  {"id":3,"title":"C","unit":"piece","stockQty":1,"available":true},
	  {"id":4,"title":"D","unit":"piece","stockQty":0,"available":true},
	  {"id":5,"title":"E","unit":"piece","stockQty":4,"available":true}]}
	`)
	got, valid, missing := stockPriorities(raw, 7, 7)
	if !valid || missing || len(got.Priorities) != 4 {
		t.Fatalf("unexpected result: %+v, valid %v, missing %v", got.Priorities, valid, missing)
	}
	for index, id := range []int64{4, 2, 3, 1} {
		if got.Priorities[index].ItemId != id {
			t.Fatalf("unexpected tie order: %+v", got.Priorities)
		}
	}
}
