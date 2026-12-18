package fulfillment

import (
	"encoding/json"
	"testing"
)

func TestLiveLocationValidation(t *testing.T) {
	for _, tc := range []struct {
		value any
		limit float64
		valid bool
	}{
		{json.Number("90"), 90, true}, {json.Number("-180"), 180, true},
		{json.Number("90.00001"), 90, false}, {json.Number("1e999"), 90, false},
		{"15", 90, false}, {nil, 90, false},
	} {
		if _, ok := locationNumber(tc.value, tc.limit); ok != tc.valid {
			t.Errorf("%v: valid=%v", tc.value, ok)
		}
	}
	for _, tc := range []struct {
		value any
		valid bool
	}{
		{"12345678-1234-4234-8234-123456789abc", true},
		{"00000000-0000-0000-0000-000000000000", false},
		{"12345678-1234-4234-8234-123456789ABC", false}, {nil, false},
	} {
		if _, ok := locationSession(tc.value); ok != tc.valid {
			t.Errorf("%v: valid=%v", tc.value, ok)
		}
	}
}
