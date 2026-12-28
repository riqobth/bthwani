package mobility

import (
	"math"
	"testing"
)

func TestRideFareEstimateHelpers(t *testing.T) {
	if !validCoord(15.3694, -90, 90) || validCoord(91, -90, 90) || validCoord(math.NaN(), -90, 90) {
		t.Fatal("coord validation mismatch")
	}
	if !validVehicleClass("economy") || !validVehicleClass("comfort") || !validVehicleClass("motorcycle") || validVehicleClass("plane") {
		t.Fatal("vehicle class validation mismatch")
	}
}
