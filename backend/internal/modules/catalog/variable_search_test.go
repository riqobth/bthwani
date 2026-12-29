package catalog

import (
	"strings"
	"testing"
)

func TestValidMeasuredSearch(t *testing.T) {
	for _, value := range []string{"تمر", "  coffee  ", "🍞", "١٢٣", strings.Repeat("🍞", 120)} {
		if !validMeasuredSearch(value) {
			t.Errorf("rejected %q", value)
		}
	}
	for _, value := range []string{"", "  ", "تمر\nخبز", "\x00", string([]byte{0xff}), strings.Repeat("🍞", 121)} {
		if validMeasuredSearch(value) {
			t.Errorf("accepted %q", value)
		}
	}
}
