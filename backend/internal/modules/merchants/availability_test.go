package merchants

import (
	"strings"
	"testing"
)

func TestDecodeSetStoreAvailability(t *testing.T) {
	validPause := `{"acceptingOrders":false,"pauseReason":"جرد المخزون","revision":"1"}`
	got, rev, ok := decodeSetStoreAvailability(strings.NewReader(validPause))
	if !ok || rev != 1 || got.AcceptingOrders || got.PauseReason != "جرد المخزون" || got.Revision != "1" {
		t.Fatalf("unexpected pause decode result: ok=%v rev=%d got=%+v", ok, rev, got)
	}

	validOpen := `{"acceptingOrders":true,"pauseReason":"","revision":"2"}`
	got, rev, ok = decodeSetStoreAvailability(strings.NewReader(validOpen))
	if !ok || rev != 2 || !got.AcceptingOrders || got.PauseReason != "" {
		t.Fatalf("unexpected open decode result: ok=%v rev=%d got=%+v", ok, rev, got)
	}

	cases := []struct {
		name string
		body string
	}{
		{"reason when accepting", `{"acceptingOrders":true,"pauseReason":"مغلق","revision":"1"}`},
		{"leading space in reason", `{"acceptingOrders":false,"pauseReason":" مغلق","revision":"1"}`},
		{"trailing space in reason", `{"acceptingOrders":false,"pauseReason":"مغلق ","revision":"1"}`},
		{"control char in reason", `{"acceptingOrders":false,"pauseReason":"مغلق\nالآن","revision":"1"}`},
		{"too long reason", `{"acceptingOrders":false,"pauseReason":"` + strings.Repeat("أ", 201) + `","revision":"1"}`},
		{"non-boolean acceptingOrders", `{"acceptingOrders":"false","pauseReason":"","revision":"1"}`},
		{"zero revision", `{"acceptingOrders":false,"pauseReason":"","revision":"0"}`},
		{"leading zero revision", `{"acceptingOrders":false,"pauseReason":"","revision":"01"}`},
		{"numeric revision", `{"acceptingOrders":false,"pauseReason":"","revision":1}`},
		{"extra field", `{"acceptingOrders":false,"pauseReason":"","revision":"1","extra":1}`},
		{"missing field", `{"acceptingOrders":false,"revision":"1"}`},
	}
	for _, tc := range cases {
		if _, _, ok := decodeSetStoreAvailability(strings.NewReader(tc.body)); ok {
			t.Errorf("%s: expected decode failure, got ok=true", tc.name)
		}
	}
}
