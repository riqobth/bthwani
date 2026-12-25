// Package shopping implements the domain state machine and quote/custody
// invariants for assisted global shopping and local distribution (#91).
// It is intentionally separate from parcel transport and Store checkout.
package shopping

import (
	"errors"
	"net/url"
	"strings"
	"time"
	"unicode/utf8"
)

type State string

const (
	StateDraft                   State = "draft"
	StateQuoted                  State = "quoted"
	StateAccepted                State = "accepted"
	StatePurchasing              State = "purchasing"
	StatePurchaseUnknown         State = "purchase_unknown"
	StatePurchased               State = "purchased"
	StateReceivedHub             State = "received_hub"
	StateGroupedAssigned         State = "grouped_assigned"
	StateDelivered               State = "delivered"
	StateDeliveryUnverified      State = "delivery_unverified"
	StateGroupUnverified         State = "group_assignment_unverified"
	StateLegacyDeliveryConfirmed State = "legacy_delivery_confirmed"
	StateLegacyHubUnverified     State = "legacy_hub_unverified"
	StateCancelled               State = "cancelled"
)

type PurchaseOutcome string

const (
	OutcomeConfirmed PurchaseOutcome = "confirmed"
	OutcomeFailed    PurchaseOutcome = "failed"
	OutcomeUnknown   PurchaseOutcome = "unknown"
)

var (
	ErrInvalidQuote     = errors.New("shopping: invalid itemized quote")
	ErrCurrencyMismatch = errors.New("shopping: invalid currency code")
	ErrInvalidRequest   = errors.New("shopping: invalid creation request")
)

// Quote captures an immutable itemized price offer for a shopping request.
type Quote struct {
	Revision               int64      `json:"revision"`
	Currency               string     `json:"currency"`
	ProductMinor           int64      `json:"productMinor"`
	InternationalShipMinor int64      `json:"internationalShipMinor"`
	DutiesFeesMinor        int64      `json:"dutiesFeesMinor"`
	LocalDeliveryMinor     int64      `json:"localDeliveryMinor"`
	ExpiresAt              time.Time  `json:"expiresAt"`
	EstimatedDeliveryAt    *time.Time `json:"estimatedDeliveryAt"`
}

// TotalMinor returns the exact sum of all itemized components.
func (q Quote) TotalMinor() (int64, error) {
	if len(q.Currency) != 3 || strings.Trim(q.Currency, "ABCDEFGHIJKLMNOPQRSTUVWXYZ") != "" {
		return 0, ErrCurrencyMismatch
	}
	if q.Revision < 1 || q.ProductMinor <= 0 || q.InternationalShipMinor < 0 || q.DutiesFeesMinor < 0 || q.LocalDeliveryMinor < 0 {
		return 0, ErrInvalidQuote
	}
	if q.ExpiresAt.IsZero() {
		return 0, ErrInvalidQuote
	}
	var total int64
	for _, amount := range []int64{q.ProductMinor, q.InternationalShipMinor, q.DutiesFeesMinor, q.LocalDeliveryMinor} {
		if amount > 9007199254740991-total {
			return 0, ErrInvalidQuote
		}
		total += amount
	}
	return total, nil
}

// validateCreation checks wire limits and returns the normalized product URL.
// Lifecycle transitions and custody are enforced by the database owner.
func validateCreation(productURL, options string, quantity int64) (string, error) {
	u, err := url.Parse(strings.TrimSpace(productURL))
	if err != nil || (u.Scheme != "https" && u.Scheme != "http") || u.Host == "" || u.User != nil ||
		utf8.RuneCountInString(u.String()) > 2048 || utf8.RuneCountInString(options) > 500 ||
		quantity < 1 || quantity > 9007199254740991 {
		return "", ErrInvalidRequest
	}
	return u.String(), nil
}
