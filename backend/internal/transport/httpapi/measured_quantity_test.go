package httpapi

import (
	"encoding/json"
	"testing"
)

func TestMeasuredQuantityExactReview(t *testing.T) {
	for _, tc := range []struct {
		rate int64
		base int32
		want int64
		ok   bool
	}{
		{1250, 400, 500, true}, {1250, 1, 0, false}, {0, 1, 0, true},
		{9007199254740991, 1000, 9007199254740991, true},
		{9007199254740991, 2000, 0, false}, {-1, 1000, 0, false}, {1, 0, 0, false},
	} {
		got, ok := measuredAmount(tc.rate, tc.base)
		if got != tc.want || ok != tc.ok {
			t.Fatalf("rate %d base %d got %d/%t", tc.rate, tc.base, got, ok)
		}
	}
	fields := map[string]any{"kind": "mass", "baseUnit": "غ", "requestedBase": json.Number("400"),
		"basisBase": json.Number("1000"), "rateMinor": json.Number("1250"), "currency": "YER",
		"offerRevision": "9223372036854775807", "amountMinor": json.Number("500")}
	if _, ok := ParseMeasuredQuantity(fields); !ok {
		t.Fatal("valid measurement rejected")
	}
	for key, invalid := range map[string]any{"kind": "volume", "baseUnit": "مل", "requestedBase": json.Number("1"),
		"basisBase": json.Number("1"), "rateMinor": json.Number("-1"), "currency": "yer",
		"offerRevision": "9223372036854775808", "amountMinor": json.Number("501")} {
		copy := make(map[string]any, len(fields))
		for k, v := range fields {
			copy[k] = v
		}
		copy[key] = invalid
		if _, ok := ParseMeasuredQuantity(copy); ok {
			t.Fatalf("accepted invalid %s", key)
		}
	}
}
