package fulfillment

import (
	"math"
	"testing"
)

func TestFreshnessValidationHelpers(t *testing.T) {
	if !validLatLng(15.3694, 44.1910) {
		t.Fatal("expected valid Sana'a coordinates")
	}
	if validLatLng(91, 44) || validLatLng(15, 181) || validLatLng(math.NaN(), 44) || validLatLng(15, math.Inf(1)) {
		t.Fatal("expected invalid coordinates to be rejected")
	}
	if th, ok := validThresholdMinutes(nil); !ok || th != 15 {
		t.Fatalf("expected default 15, got %d %v", th, ok)
	}
	bad := 0
	if _, ok := validThresholdMinutes(&bad); ok {
		t.Fatal("expected 0 threshold to be rejected")
	}
	over := 121
	if _, ok := validThresholdMinutes(&over); ok {
		t.Fatal("expected 121 threshold to be rejected")
	}
}
