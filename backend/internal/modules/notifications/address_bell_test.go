package notifications

import (
	"strings"
	"testing"
)

func TestDecodeAddressBell(t *testing.T) {
	for _, tc := range []struct {
		body  string
		valid bool
	}{
		{`{"mode":"sound","quietStartMinute":null,"quietEndMinute":null,"revision":"0"}`, true},
		{`{"mode":"vibrate","quietStartMinute":1320,"quietEndMinute":420,"revision":"3"}`, true},
		{`{"mode":"silent","quietStartMinute":0,"quietEndMinute":1,"revision":"1"}`, true},
		{`{"mode":"sound","quietStartMinute":null,"quietEndMinute":1,"revision":"1"}`, false},
		{`{"mode":"sound","quietStartMinute":1,"quietEndMinute":1,"revision":"1"}`, false},
		{`{"mode":"sound","quietStartMinute":1440,"quietEndMinute":1,"revision":"1"}`, false},
		{`{"mode":"sound","quietStartMinute":0,"quietEndMinute":1439,"revision":"1"}`, true},
		{`{"mode":"sound","quietStartMinute":1,"quietEndMinute":1440,"revision":"1"}`, false},
		{`{"mode":"sound","quietStartMinute":-1,"quietEndMinute":1,"revision":"1"}`, false},
		{`{"mode":"sound","quietStartMinute":1,"quietEndMinute":4294967297,"revision":"1"}`, false},
		{`{"mode":"sound","quietStartMinute":4294967297,"quietEndMinute":1,"revision":"1"}`, false},
		{`{"mode":"other","quietStartMinute":null,"quietEndMinute":null,"revision":"0"}`, false},
		{`{"mode":"sound","quietStartMinute":null,"quietEndMinute":null,"revision":"01"}`, false},
		{`{"mode":"sound","quietStartMinute":null,"quietEndMinute":null,"revision":"9223372036854775807"}`, false},
		{`{"mode":"sound","quietStartMinute":null,"revision":"0"}`, false},
	} {
		_, _, ok := decodeAddressBell(strings.NewReader(tc.body))
		if ok != tc.valid {
			t.Errorf("unexpected validity %v for %s", ok, tc.body)
		}
	}
}
