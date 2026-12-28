package inventory

import (
	"encoding/json"
	"testing"
)

func TestStockPrioritiesUseCurrentComparableOffers(t *testing.T) {
	snapshot := map[string]any{
		"performance": map[string]any{
			"storeId": 10, "days": 7, "from": "2026-01-01T00:00:00Z", "until": "2026-01-08T00:00:00Z",
			"topItems": []any{
				map[string]any{"itemId": 1, "title": "Tea", "unit": "piece", "orderCount": 4},
				map[string]any{"itemId": 2, "title": "Milk", "unit": "piece", "orderCount": 2},
				map[string]any{"itemId": 3, "title": "Old", "unit": "piece", "orderCount": 2},
				map[string]any{"itemId": 4, "title": "Rice", "unit": "g", "orderCount": 2, "measurementKind": "mass"},
				map[string]any{"itemId": 5, "title": "Bread", "unit": "piece", "orderCount": 2},
			},
		},
		"stock": []any{
			map[string]any{"id": 1, "title": "Tea", "unit": "piece", "stockQty": 2, "available": true},
			map[string]any{"id": 2, "title": "Milk", "unit": "piece", "stockQty": 0, "available": true},
			map[string]any{"id": 3, "title": "New", "unit": "piece", "stockQty": 0, "available": true},
			map[string]any{"id": 4, "title": "Rice", "unit": "g", "stockQty": 0, "available": true},
			map[string]any{"id": 5, "title": "Bread", "unit": "piece", "stockQty": 0, "available": false},
		},
	}
	raw, err := json.Marshal(snapshot)
	if err != nil {
		t.Fatal(err)
	}
	result, valid, missing := stockPriorities(raw, 10, 7)
	if !valid || missing || len(result.Priorities) != 2 {
		t.Fatalf("unexpected result: %+v, valid %t, missing %t", result, valid, missing)
	}
	if result.Priorities[0].ItemId != 2 || result.Priorities[0].Attention != "empty" ||
		result.Priorities[1].ItemId != 1 || result.Priorities[1].Attention != "low" {
		t.Fatalf("unexpected priority order: %+v", result.Priorities)
	}
	if _, valid, _ := stockPriorities(raw, 11, 7); valid {
		t.Fatal("accepted another Store's performance")
	}
	if _, valid, _ := stockPriorities(raw, 10, 30); valid {
		t.Fatal("accepted another performance window")
	}
}
