package inventory

import "testing"

func TestClassifyStock(t *testing.T) {
	for _, test := range []struct {
		quantity  int32
		attention StockAttention
		found     bool
	}{
		{-1, "", false},
		{0, AttentionEmpty, true},
		{1, AttentionLow, true},
		{3, AttentionLow, true},
		{4, "", false},
	} {
		attention, found := ClassifyStock(test.quantity)
		if attention != test.attention || found != test.found {
			t.Errorf("ClassifyStock(%d) = %q, %t, want %q, %t",
				test.quantity, attention, found, test.attention, test.found)
		}
	}
}
