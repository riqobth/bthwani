package finance

import (
	"strings"
	"testing"
)

func TestDecodeFinanceInputs(t *testing.T) {
	validCredit := `{"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed","personId":1,"amountMinor":1000,"currency":"YER"}`
	gotCredit, ok := decodeCreditWallet(strings.NewReader(validCredit))
	if !ok || gotCredit.PersonId != 1 || gotCredit.AmountMinor != 1000 || gotCredit.Currency != "YER" {
		t.Fatalf("valid credit rejected: (%+v, %v)", gotCredit, ok)
	}
	for _, raw := range []string{
		`{}`,
		strings.Replace(validCredit, `"amountMinor":1000`, `"amountMinor":0`, 1),
		strings.Replace(validCredit, `"amountMinor":1000`, `"amountMinor":10.5`, 1),
		strings.Replace(validCredit, `"personId":1`, `"personId":0`, 1),
		strings.Replace(validCredit, `"currency":"YER"`, `"currency":"yer"`, 1),
		strings.Replace(validCredit, `"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed"`, `"requestId":"bad"`, 1),
	} {
		if _, ok := decodeCreditWallet(strings.NewReader(raw)); ok {
			t.Errorf("invalid credit accepted: %s", raw)
		}
	}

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
