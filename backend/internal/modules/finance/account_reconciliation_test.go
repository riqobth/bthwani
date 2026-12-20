package finance

import (
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"testing"
)

func TestAccountReconciliationExactAmounts(t *testing.T) {
	good := httpapi.LedgerAccountReconciliation{AccountId: 1, Currency: "YER", RecordedMinor: "1",
		PostedMinor: "18014398509481982", DifferenceMinor: "-18014398509481981", CurrencyMismatchCount: "0", Status: httpapi.LedgerAccountReconciliationStatusBalanceMismatch}
	if !validAccountReconciliation(good, 1) {
		t.Fatal("valid exact difference rejected")
	}
	for _, change := range []func(*httpapi.LedgerAccountReconciliation){
		func(v *httpapi.LedgerAccountReconciliation) { v.AccountId = 2 },
		func(v *httpapi.LedgerAccountReconciliation) { v.PostedMinor = "018014398509481982" },
		func(v *httpapi.LedgerAccountReconciliation) { v.DifferenceMinor = "0" },
		func(v *httpapi.LedgerAccountReconciliation) { v.CurrencyMismatchCount = "-1" },
		func(v *httpapi.LedgerAccountReconciliation) {
			v.Status = httpapi.LedgerAccountReconciliationStatusMatched
		},
	} {
		v := good
		change(&v)
		if validAccountReconciliation(v, 1) {
			t.Errorf("invalid result accepted: %+v", v)
		}
	}
	good.CurrencyMismatchCount = "1"
	good.Status = httpapi.LedgerAccountReconciliationStatusCurrencyMismatch
	if !validAccountReconciliation(good, 1) {
		t.Fatal("currency mismatch rejected")
	}
}
