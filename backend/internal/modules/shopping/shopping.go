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
	StateDraft           State = "draft"
	StateQuoted          State = "quoted"
	StateAccepted        State = "accepted"
	StatePurchasing      State = "purchasing"
	StatePurchaseUnknown State = "purchase_unknown"
	StatePurchased       State = "purchased"
	StateReceivedHub     State = "received_hub"
	StateGroupedAssigned State = "grouped_assigned"
	StateDelivered       State = "delivered"
	StateCancelled       State = "cancelled"
)

type PurchaseOutcome string

const (
	OutcomeConfirmed PurchaseOutcome = "confirmed"
	OutcomeFailed    PurchaseOutcome = "failed"
	OutcomeUnknown   PurchaseOutcome = "unknown"
)

var (
	ErrInvalidURL        = errors.New("shopping: invalid external product url")
	ErrInvalidQuantity   = errors.New("shopping: quantity must be positive")
	ErrInvalidQuote      = errors.New("shopping: invalid itemized quote")
	ErrQuoteExpired      = errors.New("shopping: quote has expired")
	ErrRevisionConflict  = errors.New("shopping: revision mismatch")
	ErrInvalidTransition = errors.New("shopping: invalid lifecycle transition")
	ErrMissingHubReceipt = errors.New("shopping: hub receipt required before local assignment")
	ErrUnknownPurchase   = errors.New("shopping: unknown purchase outcome requires reconciliation")
	ErrCurrencyMismatch  = errors.New("shopping: invalid currency code")
	ErrInvalidRequest    = errors.New("shopping: invalid creation request")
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

// Request models an assisted global shopping lifecycle record.
type Request struct {
	ID                int64
	CustomerID        int64
	ProductURL        string
	Quantity          int64
	State             State
	Revision          int64
	Quote             *Quote
	AcceptedQuoteRev  int64
	PurchaseRef       string
	HubReceiptID      int64
	LocalGroupID      string
	AssignedCaptainID int64
}

// NewRequest validates and creates a draft global shopping request.
func NewRequest(id, customerID int64, productURL string, quantity int64) (Request, error) {
	u, err := url.Parse(strings.TrimSpace(productURL))
	if err != nil || (u.Scheme != "https" && u.Scheme != "http") || u.Host == "" || u.User != nil {
		return Request{}, ErrInvalidURL
	}
	if quantity < 1 {
		return Request{}, ErrInvalidQuantity
	}
	return Request{
		ID:         id,
		CustomerID: customerID,
		ProductURL: u.String(),
		Quantity:   quantity,
		State:      StateDraft,
		Revision:   1,
	}, nil
}

func validateCreation(productURL, options string, quantity int64) (Request, error) {
	req, err := NewRequest(0, 0, productURL, quantity)
	if err != nil || utf8.RuneCountInString(req.ProductURL) > 2048 ||
		utf8.RuneCountInString(options) > 500 || quantity > 9007199254740991 {
		return Request{}, ErrInvalidRequest
	}
	return req, nil
}

// IssueQuote attaches a new itemized quote revision and moves draft/quoted -> quoted.
func (r *Request) IssueQuote(expectedRev int64, q Quote, now time.Time) error {
	if r.Revision != expectedRev {
		return ErrRevisionConflict
	}
	if r.State != StateDraft && r.State != StateQuoted {
		return ErrInvalidTransition
	}
	if _, err := q.TotalMinor(); err != nil {
		return err
	}
	if !q.ExpiresAt.After(now) {
		return ErrQuoteExpired
	}
	copyQ := q
	r.Quote = &copyQ
	r.State = StateQuoted
	r.Revision++
	return nil
}

// AcceptQuote records explicit customer acceptance for the exact current quote revision.
func (r *Request) AcceptQuote(expectedRev, quoteRev int64, now time.Time) error {
	if r.Revision != expectedRev {
		return ErrRevisionConflict
	}
	if r.State != StateQuoted || r.Quote == nil {
		return ErrInvalidTransition
	}
	if r.Quote.Revision != quoteRev {
		return ErrRevisionConflict
	}
	if !r.Quote.ExpiresAt.After(now) {
		return ErrQuoteExpired
	}
	r.AcceptedQuoteRev = quoteRev
	r.State = StateAccepted
	r.Revision++
	return nil
}

// BeginPurchase transitions accepted -> purchasing only when a quote was accepted.
func (r *Request) BeginPurchase(expectedRev int64) error {
	if r.Revision != expectedRev {
		return ErrRevisionConflict
	}
	if r.State != StateAccepted || r.AcceptedQuoteRev == 0 {
		return ErrInvalidTransition
	}
	r.State = StatePurchasing
	r.Revision++
	return nil
}

// RecordPurchaseOutcome resolves an in-flight or unknown purchase attempt.
func (r *Request) RecordPurchaseOutcome(expectedRev int64, outcome PurchaseOutcome, ref string) error {
	if r.Revision != expectedRev {
		return ErrRevisionConflict
	}
	if r.State != StatePurchasing && r.State != StatePurchaseUnknown {
		return ErrInvalidTransition
	}
	switch outcome {
	case OutcomeConfirmed:
		if strings.TrimSpace(ref) == "" {
			return ErrInvalidTransition
		}
		r.PurchaseRef = strings.TrimSpace(ref)
		r.State = StatePurchased
	case OutcomeFailed:
		r.State = StateAccepted
	case OutcomeUnknown:
		r.State = StatePurchaseUnknown
	default:
		return ErrInvalidTransition
	}
	r.Revision++
	return nil
}

// RecordHubReceipt records international receipt at the local hub.
func (r *Request) RecordHubReceipt(expectedRev, receiptID int64) error {
	if r.Revision != expectedRev {
		return ErrRevisionConflict
	}
	if r.State != StatePurchased || receiptID < 1 {
		return ErrInvalidTransition
	}
	r.HubReceiptID = receiptID
	r.State = StateReceivedHub
	r.Revision++
	return nil
}

// AssignLocalGroup links an order to a manual multi-order Captain delivery group
// only after international receipt at the local hub is recorded.
func (r *Request) AssignLocalGroup(expectedRev int64, groupID string, captainID int64) error {
	if r.Revision != expectedRev {
		return ErrRevisionConflict
	}
	if r.HubReceiptID < 1 {
		return ErrMissingHubReceipt
	}
	if r.State != StateReceivedHub {
		return ErrInvalidTransition
	}
	if strings.TrimSpace(groupID) == "" || captainID < 1 {
		return ErrInvalidTransition
	}
	r.LocalGroupID = strings.TrimSpace(groupID)
	r.AssignedCaptainID = captainID
	r.State = StateGroupedAssigned
	r.Revision++
	return nil
}

// MarkDelivered completes local delivery for this individual order.
func (r *Request) MarkDelivered(expectedRev int64) error {
	if r.Revision != expectedRev {
		return ErrRevisionConflict
	}
	if r.State != StateGroupedAssigned {
		return ErrInvalidTransition
	}
	r.State = StateDelivered
	r.Revision++
	return nil
}

// Cancel cancels the request only from eligible pre-purchase states. Unknown
// purchase outcomes must be reconciled explicitly before cancellation.
func (r *Request) Cancel(expectedRev int64) error {
	if r.Revision != expectedRev {
		return ErrRevisionConflict
	}
	if r.State == StatePurchaseUnknown || r.State == StatePurchasing {
		return ErrUnknownPurchase
	}
	if r.State != StateDraft && r.State != StateQuoted && r.State != StateAccepted {
		return ErrInvalidTransition
	}
	r.State = StateCancelled
	r.Revision++
	return nil
}
