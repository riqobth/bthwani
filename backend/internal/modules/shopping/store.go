package shopping

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

// CustomerRequestRecord is the privacy-bounded Customer projection of a shopping request.
type CustomerRequestRecord struct {
	ID               int64     `json:"id"`
	ProductURL       string    `json:"productUrl"`
	OptionsText      string    `json:"optionsText"`
	Quantity         int64     `json:"quantity"`
	State            State     `json:"state"`
	AcceptedQuoteRev *int64    `json:"acceptedQuoteRevision"`
	Revision         int64     `json:"revision"`
	CreatedAt        time.Time `json:"createdAt"`
	UpdatedAt        time.Time `json:"updatedAt"`
}

// RequestResult is the durable state returned by creation and its replays.
type RequestResult struct {
	ID       int64 `json:"id"`
	State    State `json:"state"`
	Revision int64 `json:"revision"`
}

// Store reads authorized assisted global shopping projections from PostgreSQL.
type Store struct {
	db *pgxpool.Pool
}

func NewStore(db *pgxpool.Pool) *Store {
	return &Store{db: db}
}

func (s *Store) ListCustomerRequests(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]CustomerRequestRecord, error) {
	rows, err := s.db.Query(ctx, `
		SELECT id, product_url, options_text, quantity, state, accepted_quote_revision, revision, created_at, updated_at
		FROM shopping.list_customer_requests($1, $2)
	`, subject, beforeID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var out []CustomerRequestRecord
	for rows.Next() {
		var r CustomerRequestRecord
		if err := rows.Scan(&r.ID, &r.ProductURL, &r.OptionsText, &r.Quantity, &r.State, &r.AcceptedQuoteRev, &r.Revision, &r.CreatedAt, &r.UpdatedAt); err != nil {
			return nil, err
		}
		out = append(out, r)
	}
	return out, rows.Err()
}

func (s *Store) CreateRequest(ctx context.Context, subject, key uuid.UUID, productURL, optionsText string, quantity int64) (RequestResult, error) {
	req, err := validateCreation(productURL, optionsText, quantity)
	if err != nil || key == uuid.Nil {
		return RequestResult{}, ErrInvalidRequest
	}
	var result RequestResult
	err = s.db.QueryRow(ctx, `
		SELECT id, state, revision FROM shopping.create_request_once($1, $2, $3, $4, $5)
	`, subject, key, req.ProductURL, optionsText, quantity).Scan(&result.ID, &result.State, &result.Revision)
	return result, err
}

func (s *Store) CancelRequest(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64) (int64, error) {
	var nextRev int64
	err := s.db.QueryRow(ctx, `
		SELECT shopping.cancel_request($1, $2, $3)
	`, subject, requestID, expectedRevision).Scan(&nextRev)
	return nextRev, err
}

func (s *Store) IssueQuote(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64, q Quote) (int64, error) {
	if _, err := q.TotalMinor(); err != nil {
		return 0, err
	}
	var nextRev int64
	err := s.db.QueryRow(ctx, `
		SELECT shopping.issue_quote($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
	`, subject, requestID, expectedRevision, q.Revision, q.Currency, q.ProductMinor, q.InternationalShipMinor, q.DutiesFeesMinor, q.LocalDeliveryMinor, q.ExpiresAt).Scan(&nextRev)
	return nextRev, err
}

func (s *Store) AcceptQuote(ctx context.Context, subject uuid.UUID, requestID, expectedRevision, quoteRevision int64) (int64, error) {
	var nextRev int64
	err := s.db.QueryRow(ctx, `
		SELECT shopping.accept_quote($1, $2, $3, $4)
	`, subject, requestID, expectedRevision, quoteRevision).Scan(&nextRev)
	return nextRev, err
}

func (s *Store) RecordPurchaseOutcome(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64, commandID uuid.UUID, outcome PurchaseOutcome, extRef, diag string) (int64, error) {
	var nextRev int64
	err := s.db.QueryRow(ctx, `
		SELECT shopping.record_purchase_outcome($1, $2, $3, $4, $5, $6, $7)
	`, subject, requestID, expectedRevision, commandID, string(outcome), extRef, diag).Scan(&nextRev)
	return nextRev, err
}

func (s *Store) RecordHubReceipt(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64, note string) (int64, error) {
	var nextRev int64
	err := s.db.QueryRow(ctx, `
		SELECT shopping.record_hub_receipt($1, $2, $3, $4)
	`, subject, requestID, expectedRevision, note).Scan(&nextRev)
	return nextRev, err
}

func (s *Store) AssignLocalGroup(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64, groupID string, captainID int64) (int64, error) {
	var nextRev int64
	err := s.db.QueryRow(ctx, `
		SELECT shopping.assign_local_group($1, $2, $3, $4, $5)
	`, subject, requestID, expectedRevision, groupID, captainID).Scan(&nextRev)
	return nextRev, err
}
