package finance

import (
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestEntryReconciliationValidatesExactStatus(t *testing.T) {
	good := httpapi.LedgerEntryReconciliation{EntryId: 7, Currency: "YER", DebitMinor: "18014398509481982",
		CreditMinor: "18014398509481982", PostingCount: "4", CurrencyMismatchCount: "0",
		Status: httpapi.LedgerEntryReconciliationStatusBalanced}
	if !validEntryReconciliation(good, 7) || validEntryReconciliation(good, 8) {
		t.Fatal("entry scope")
	}
	cases := []struct {
		debit, credit, count, mismatch string
		status                         httpapi.LedgerEntryReconciliationStatus
		valid                          bool
	}{
		{"1", "2", "2", "0", httpapi.LedgerEntryReconciliationStatusUnbalanced, true},
		{"0", "0", "0", "0", httpapi.LedgerEntryReconciliationStatusMissingPostings, true},
		{"1", "1", "3", "1", httpapi.LedgerEntryReconciliationStatusCurrencyMismatch, true},
		{"01", "1", "2", "0", httpapi.LedgerEntryReconciliationStatusBalanced, false},
		{"1", "1", "2", "3", httpapi.LedgerEntryReconciliationStatusCurrencyMismatch, false},
		{"1", "2", "2", "0", httpapi.LedgerEntryReconciliationStatusBalanced, false},
	}
	for _, tc := range cases {
		v := good
		v.DebitMinor = tc.debit
		v.CreditMinor = tc.credit
		v.PostingCount = tc.count
		v.CurrencyMismatchCount = tc.mismatch
		v.Status = tc.status
		if validEntryReconciliation(v, 7) != tc.valid {
			t.Errorf("unexpected validation for %+v", tc)
		}
	}
}
