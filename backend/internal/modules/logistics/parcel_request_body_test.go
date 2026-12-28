package logistics

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestParcelRequestBodyRequiresOneJSONContentType(t *testing.T) {
	const pins = `{"pickupLatitude":0,"pickupLongitude":0,"dropoffLatitude":1,"dropoffLongitude":2}`
	type coordinates struct {
		PickupLatitude   float64 `json:"pickupLatitude"`
		PickupLongitude  float64 `json:"pickupLongitude"`
		DropoffLatitude  float64 `json:"dropoffLatitude"`
		DropoffLongitude float64 `json:"dropoffLongitude"`
	}
	for _, tc := range []struct {
		name, body string
		types      []string
		valid      bool
	}{
		{"JSON", pins, []string{"application/json"}, true},
		{"JSON with charset", pins, []string{"application/json; charset=utf-8"}, true},
		{"missing content type", pins, nil, false},
		{"other content type", pins, []string{"text/plain"}, false},
		{"duplicate content type", pins, []string{"application/json", "application/json"}, false},
		{"missing pin", `{"pickupLatitude":0,"pickupLongitude":0,"dropoffLatitude":1}`, []string{"application/json"}, false},
		{"null pin", `{"pickupLatitude":null,"pickupLongitude":0,"dropoffLatitude":1,"dropoffLongitude":2}`, []string{"application/json"}, false},
		{"unknown field", strings.TrimSuffix(pins, "}") + `,"extra":1}`, []string{"application/json"}, false},
		{"duplicate pin", strings.TrimSuffix(pins, "}") + `,"pickupLatitude":1}`, []string{"application/json"}, false},
		{"aliased pin", strings.TrimSuffix(pins, "}") + `,"PickupLatitude":1}`, []string{"application/json"}, false},
		{"trailing value", pins + ` {}`, []string{"application/json"}, false},
		{"trailing garbage", pins + ` garbage`, []string{"application/json"}, false},
		{"oversized", pins + strings.Repeat(" ", 8192), []string{"application/json"}, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			r := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tc.body))
			for _, contentType := range tc.types {
				r.Header.Add("Content-Type", contentType)
			}
			w := httptest.NewRecorder()
			var body coordinates
			if valid := decodeParcelBodyWithRequiredPins(w, r, &body); valid != tc.valid {
				t.Fatalf("valid = %v, want %v", valid, tc.valid)
			}
			if !tc.valid && w.Code != http.StatusBadRequest {
				t.Fatalf("invalid request returned %d", w.Code)
			}
		})
	}
}
