package finance

import (
	"testing"

	"github.com/google/uuid"
)

func TestMatchesOrderHoldAttempt(t *testing.T) {
	terms := orderPaymentTerms{Revision: "1", TotalMinor: 100, Currency: "YER"}
	hold := int64(42)
	attempt := orderPaymentAttempt{OrderID: 1, RequestID: uuid.New(), State: "held", Terms: &terms, HoldEntryID: &hold}
	if !matchesOrderHoldAttempt(attempt, true, hold, terms) {
		t.Fatal("verified hold rejected")
	}
	for _, state := range []string{"released", "settled"} {
		attempt.State = state
		if !matchesOrderHoldAttempt(attempt, true, hold, terms) {
			t.Fatalf("valid concurrent %s readback rejected", state)
		}
	}
	if matchesOrderHoldAttempt(attempt, false, hold, terms) ||
		matchesOrderHoldAttempt(attempt, true, hold+1, terms) ||
		matchesOrderHoldAttempt(attempt, true, hold, orderPaymentTerms{Revision: "2", TotalMinor: 100, Currency: "YER"}) {
		t.Fatal("unverified or mismatched hold accepted")
	}
	attempt.State = "absent"
	if matchesOrderHoldAttempt(attempt, true, hold, terms) {
		t.Fatal("absent hold accepted")
	}
}
