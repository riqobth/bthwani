package finance

import (
	"strings"
	"testing"
)

func TestDecodeFinanceInputs(t *testing.T) {
	if gotPay, ok := decodeOrderPay(strings.NewReader(`{"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed"}`)); !ok || gotPay.RequestId.String() != "50e74c88-456a-40cf-a116-36f96bea05ed" {
		t.Fatal("valid order pay rejected")
	}
	for _, raw := range []string{`{}`, `{"requestId":"bad"}`, `{"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed","extra":"1"}`} {
		if _, ok := decodeOrderPay(strings.NewReader(raw)); ok {
			t.Errorf("invalid pay accepted: %s", raw)
		}
	}

	if bps, ok := decodeOrderSettle(strings.NewReader(`{"commissionBps":500}`)); !ok || bps != 500 {
		t.Fatal("valid settle rejected")
	}
	for _, raw := range []string{`{}`, `{"commissionBps":-1}`, `{"commissionBps":5001}`, `{"commissionBps":5.5}`, `{"commissionBps":"500"}`} {
		if _, ok := decodeOrderSettle(strings.NewReader(raw)); ok {
			t.Errorf("invalid settle accepted: %s", raw)
		}
	}
}
