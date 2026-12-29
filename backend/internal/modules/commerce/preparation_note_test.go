package commerce

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestReviewedPreparationNoteValidation(t *testing.T) {
	version := strings.Repeat("a", 64)
	for _, tc := range []struct {
		name  string
		note  any
		valid bool
	}{
		{"Arabic", map[string]any{"text": "بدون ملح", "identityVersion": version}, true},
		{"Unicode limit", map[string]any{"text": strings.Repeat("🍞", 300), "identityVersion": version}, true},
		{"too long", map[string]any{"text": strings.Repeat("🍞", 301), "identityVersion": version}, false},
		{"whitespace", map[string]any{"text": " بدون ملح", "identityVersion": version}, false},
		{"control", map[string]any{"text": "بدون\nملح", "identityVersion": version}, false},
		{"missing fence", map[string]any{"text": "بدون ملح"}, false},
		{"extra field", map[string]any{"text": "بدون ملح", "identityVersion": version, "extra": true}, false},
		{"null", nil, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			body, _ := json.Marshal(map[string]any{"requestId": "11111111-1111-4111-8111-111111111111", "storeId": 2,
				"expectedTotalMinor": 100, "items": []any{map[string]any{"itemId": 12, "quantity": 1, "preparationNote": tc.note,
					"expected": map[string]any{"title": "خبز", "unit": "عبوة", "priceMinor": 100, "currency": "YER"}}}})
			input, _, _, ok := decodeCreateOrder(strings.NewReader(string(body)))
			if ok != tc.valid {
				t.Fatalf("valid=%v, want %v", ok, tc.valid)
			}
			if ok {
				canonical, err := checkoutBody(input)
				if err != nil || !strings.Contains(string(canonical), version) || input.Items[0].PreparationNote == nil {
					t.Fatal("reviewed note identity was not retained")
				}
			}
		})
	}
}
