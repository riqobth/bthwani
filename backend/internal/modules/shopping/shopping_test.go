package shopping

import (
	"errors"
	"testing"
	"time"
)

func TestFullLifecycleWithUnknownRecovery(t *testing.T) {
	now := time.Date(2026, 12, 25, 5, 0, 0, 0, time.UTC)
	req, err := NewRequest(10, 77, "https://store.example/item/123", 2)
	if err != nil {
		t.Fatalf("NewRequest failed: %v", err)
	}
	quote := Quote{
		Revision:               1,
		Currency:               "USD",
		ProductMinor:           5000,
		InternationalShipMinor: 1500,
		DutiesFeesMinor:        500,
		LocalDeliveryMinor:     300,
		ExpiresAt:              now.Add(24 * time.Hour),
	}
	total, err := quote.TotalMinor()
	if err != nil || total != 7300 {
		t.Fatalf("unexpected total: total=%d err=%v", total, err)
	}
	if err := req.IssueQuote(1, quote, now); err != nil {
		t.Fatalf("IssueQuote failed: %v", err)
	}
	if err := req.AcceptQuote(2, 1, now.Add(time.Hour)); err != nil {
		t.Fatalf("AcceptQuote failed: %v", err)
	}
	if err := req.BeginPurchase(3); err != nil {
		t.Fatalf("BeginPurchase failed: %v", err)
	}
	if err := req.RecordPurchaseOutcome(4, OutcomeUnknown, ""); err != nil {
		t.Fatalf("RecordPurchaseOutcome unknown failed: %v", err)
	}
	if err := req.Cancel(5); !errors.Is(err, ErrUnknownPurchase) {
		t.Fatalf("expected ErrUnknownPurchase on cancel, got %v", err)
	}
	if err := req.RecordPurchaseOutcome(5, OutcomeConfirmed, "SYNTH-PO-1"); err != nil {
		t.Fatalf("reconcile confirmed failed: %v", err)
	}
	if err := req.AssignLocalGroup(6, "GRP-1", 42); !errors.Is(err, ErrMissingHubReceipt) {
		t.Fatalf("expected ErrMissingHubReceipt before hub receipt, got %v", err)
	}
	if err := req.RecordHubReceipt(6, 9001); err != nil {
		t.Fatalf("RecordHubReceipt failed: %v", err)
	}
	if err := req.AssignLocalGroup(7, "GRP-1", 42); err != nil {
		t.Fatalf("AssignLocalGroup failed: %v", err)
	}
	if err := req.MarkDelivered(8); err != nil {
		t.Fatalf("MarkDelivered failed: %v", err)
	}
	if req.State != StateDelivered || req.Revision != 9 || req.PurchaseRef != "SYNTH-PO-1" {
		t.Fatalf("unexpected final state: %+v", req)
	}
}

func TestGuardsAndExpiry(t *testing.T) {
	now := time.Date(2026, 12, 25, 5, 0, 0, 0, time.UTC)
	if _, err := NewRequest(1, 2, "ftp://bad.example/item", 1); !errors.Is(err, ErrInvalidURL) {
		t.Fatalf("expected ErrInvalidURL, got %v", err)
	}
	if _, err := NewRequest(1, 2, "https://store.example/item", 0); !errors.Is(err, ErrInvalidQuantity) {
		t.Fatalf("expected ErrInvalidQuantity, got %v", err)
	}
	req, err := NewRequest(2, 5, "https://store.example/item", 1)
	if err != nil {
		t.Fatal(err)
	}
	q := Quote{Revision: 1, Currency: "YER", ProductMinor: 1000, ExpiresAt: now.Add(time.Minute)}
	if err := req.IssueQuote(1, q, now); err != nil {
		t.Fatal(err)
	}
	if err := req.AcceptQuote(2, 1, now.Add(2*time.Minute)); !errors.Is(err, ErrQuoteExpired) {
		t.Fatalf("expected ErrQuoteExpired, got %v", err)
	}
	if err := req.AcceptQuote(2, 99, now); !errors.Is(err, ErrRevisionConflict) {
		t.Fatalf("expected ErrRevisionConflict, got %v", err)
	}
	if err := req.Cancel(2); err != nil {
		t.Fatalf("expected cancel allowed from quoted state, got %v", err)
	}
}

func TestQuoteAmountsRemainWithinWirePrecision(t *testing.T) {
	q := Quote{Revision: 1, Currency: "USD", ProductMinor: 9007199254740990,
		InternationalShipMinor: 1, ExpiresAt: time.Unix(2000000000, 0)}
	if total, err := q.TotalMinor(); err != nil || total != 9007199254740991 {
		t.Fatalf("safe boundary rejected: %d %v", total, err)
	}
	q.DutiesFeesMinor = 1
	if _, err := q.TotalMinor(); !errors.Is(err, ErrInvalidQuote) {
		t.Fatalf("expected unsafe total rejected, got %v", err)
	}
	q.ProductMinor = 1
	q.InternationalShipMinor = 9223372036854775807
	if _, err := q.TotalMinor(); !errors.Is(err, ErrInvalidQuote) {
		t.Fatalf("expected overflowing total rejected, got %v", err)
	}
	q.Currency = "123"
	if _, err := q.TotalMinor(); !errors.Is(err, ErrCurrencyMismatch) {
		t.Fatalf("expected invalid currency rejected, got %v", err)
	}
}
