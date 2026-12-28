package finance

import (
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestValidAccountingPeriodAndAdjustment(t *testing.T) {
	now := time.Now().UTC()
	earlier := now.Add(-24 * time.Hour)
	req := uuid.MustParse("00000000-0000-4000-8000-000000000001")

	p := httpapi.AccountingPeriod{
		Id:        1,
		PeriodKey: "2026-11",
		StartsAt:  earlier,
		EndsAt:    now,
		Status:    httpapi.AccountingPeriodStatusClosed,
		LockedBy:  "10",
		LockedAt:  now,
		LockNote:  "Monthly close",
		RequestId: req,
	}
	if !validAccountingPeriod(p) {
		t.Fatal("expected valid accounting period")
	}
	badPeriod := p
	badPeriod.PeriodKey = "2026-13"
	if validAccountingPeriod(badPeriod) {
		t.Fatal("expected invalid period key")
	}

	adj := httpapi.PeriodAdjustment{
		Id:              1,
		RequestId:       req,
		EntryId:         20,
		OriginalEntryId: 10,
		ClosedPeriodId:  1,
		DebitAccountId:  100,
		CreditAccountId: 200,
		Currency:        "YER",
		AmountMinor:     500,
		Reason:          "Fix settlement split",
		PostedBy:        "10",
		PostedAt:        now,
	}
	if !validPeriodAdjustment(adj) {
		t.Fatal("expected valid period adjustment")
	}
	badAdj := adj
	badAdj.CreditAccountId = 100
	if validPeriodAdjustment(badAdj) {
		t.Fatal("expected rejection for identical debit/credit accounts")
	}
}
