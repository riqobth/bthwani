package shopping

import (
	"errors"
	"testing"
	"time"
)

func TestShoppingCreationValidation(t *testing.T) {
	for _, tc := range []struct {
		url, options string
		quantity     int64
		valid        bool
	}{
		{" https://store.example/item/123 ", "blue", 2, true},
		{"ftp://bad.example/item", "", 1, false},
		{"https://user:secret@store.example/item", "", 1, false},
		{"https://store.example/item", "", 0, false},
		{"https://store.example/item", "", 9007199254740992, false},
	} {
		normalized, err := validateCreation(tc.url, tc.options, tc.quantity)
		if tc.valid && (err != nil || normalized != "https://store.example/item/123") ||
			!tc.valid && !errors.Is(err, ErrInvalidRequest) {
			t.Errorf("validation for %q: %q, %v", tc.url, normalized, err)
		}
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
