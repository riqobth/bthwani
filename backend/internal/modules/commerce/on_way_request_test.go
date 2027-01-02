package commerce

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestOnWayRequestRequiresPlatformDelivery(t *testing.T) {
	body := map[string]any{
		"requestId": "00000000-0000-4000-8000-000000000001", "storeId": 1, "expectedTotalMinor": 100,
		"items": []any{map[string]any{"itemId": 2, "quantity": 1, "expected": map[string]any{
			"title": "Item", "unit": "unit", "currency": "USD", "priceMinor": 100,
		}}},
		"handoverMethod": "delivery", "deliverySource": "bthwani",
		"deliveryDestination": map[string]any{"serviceAreaId": 1, "address": "Address", "recipientName": "Recipient"},
	}
	for _, tc := range []struct {
		text   any
		source string
		valid  bool
	}{
		{"أخبرني عند الوصول", "bthwani", true}, {"", "bthwani", false},
		{" نص", "bthwani", false}, {"نص\nآخر", "bthwani", false},
		{strings.Repeat("أ", 301), "bthwani", false}, {nil, "bthwani", false},
		{"أخبرني عند الوصول", "store", false},
	} {
		body["onTheWayRequest"], body["deliverySource"] = tc.text, tc.source
		encoded, err := json.Marshal(body)
		if err != nil {
			t.Fatal(err)
		}
		parsed, _, _, ok := decodeCreateOrder(strings.NewReader(string(encoded)))
		if ok != tc.valid || ok && (parsed.OnTheWayRequest == nil || *parsed.OnTheWayRequest != tc.text) {
			t.Fatalf("unexpected validation for %#v", tc)
		}
	}
}
