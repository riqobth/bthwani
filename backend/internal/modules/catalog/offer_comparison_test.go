package catalog

import "testing"

func TestPublicOfferComparisonValidation(t *testing.T) {
	valid := `{"storeId":1,"itemId":2,"title":"عسل","unit":"عبوة","priceMinor":10,"currency":"YER","attributes":{"عضوي":true,"وزن":2}}`
	if !validPublicOfferComparison([]byte(valid), 1, 2) {
		t.Fatal("valid comparison rejected")
	}
	for _, raw := range []string{
		`{"storeId":1,"itemId":2,"title":"عسل","unit":"عبوة","priceMinor":10,"currency":"YER","attributes":{},"stockQty":3}`,
		`{"storeId":1,"itemId":2,"title":"عسل","unit":"عبوة","currency":"YER","attributes":{}}`,
		`{"storeId":1,"itemId":3,"title":"عسل","unit":"عبوة","priceMinor":10,"currency":"YER","attributes":{}}`,
		`{"storeId":1,"itemId":2,"title":"عسل","unit":"عبوة","priceMinor":-1,"currency":"YER","attributes":{}}`,
		`{"storeId":1,"itemId":2,"title":"عسل","unit":"عبوة","priceMinor":10,"currency":"YER","attributes":{"x":[]}}`,
		`{"storeId":1,"itemId":2,"title":"عسل","unit":"عبوة","priceMinor":10,"currency":"YER","measurement":"unknown","attributes":{}}`,
	} {
		if validPublicOfferComparison([]byte(raw), 1, 2) {
			t.Fatalf("invalid comparison accepted: %s", raw)
		}
	}
}
