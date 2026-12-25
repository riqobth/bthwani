package httpapi

import "testing"

func TestDecodeAssignedVehicle(t *testing.T) {
	valid := `{"vehicleType":"car","plateNumber":"ABC-123","makeModel":"Sedan","color":"white"}`
	if got, err := DecodeAssignedVehicle([]byte(valid)); err != nil || got == nil || got.PlateNumber != "ABC-123" {
		t.Fatalf("valid snapshot: %+v, %v", got, err)
	}
	for _, raw := range []string{
		`{}`, `{"vehicleType":"car","plateNumber":"ABC","makeModel":"Sedan","color":"white","vehicleId":1}`,
		`{"vehicleType":"truck","plateNumber":"ABC","makeModel":"Sedan","color":"white"}`,
		`{"vehicleType":"car","plateNumber":" ABC","makeModel":"Sedan","color":"white"}`,
		`{"vehicleType":"car","plateNumber":"ABC","makeModel":"Sedan","color":"white"}{}`,
	} {
		if _, err := DecodeAssignedVehicle([]byte(raw)); err == nil {
			t.Errorf("accepted invalid snapshot %s", raw)
		}
	}
	for _, raw := range [][]byte{nil, []byte("null")} {
		if got, err := DecodeAssignedVehicle(raw); got != nil || err != nil {
			t.Errorf("legacy snapshot: %+v, %v", got, err)
		}
	}
}
