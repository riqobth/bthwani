package fulfillment

import "testing"

func TestValidRadiusConfig(t *testing.T) {
	if !validRadiusConfig(2000, 1500, 10000) {
		t.Fatal("expected valid default radius config")
	}
	if validRadiusConfig(5000, 1500, 3000) {
		t.Fatal("expected max < base to be rejected")
	}
	if validRadiusConfig(400, 1000, 5000) || validRadiusConfig(2000, 1000, 35000) {
		t.Fatal("expected out-of-bounds radius config to be rejected")
	}
}
