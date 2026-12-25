package shopping

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

// CustomerRequestRecord is the privacy-bounded Customer projection of a shopping request.
type CustomerRequestRecord struct {
	ID               int64
	ProductURL       string
	OptionsText      string
	Quantity         int64
	State            State
	AcceptedQuoteRev *int64
	Revision         int64
	CreatedAt        time.Time
	UpdatedAt        time.Time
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

func (s *Store) CreateRequest(ctx context.Context, subject uuid.UUID, productURL, optionsText string, quantity int64) (int64, error) {
	if _, err := NewRequest(0, 0, productURL, quantity); err != nil {
		return 0, err
	}
	var id int64
	err := s.db.QueryRow(ctx, `
		SELECT shopping.create_request($1, $2, $3, $4)
	`, subject, productURL, optionsText, quantity).Scan(&id)
	return id, err
}

func (s *Store) CancelRequest(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64) (int64, error) {
	var nextRev int64
	err := s.db.QueryRow(ctx, `
		SELECT shopping.cancel_request($1, $2, $3)
	`, subject, requestID, expectedRevision).Scan(&nextRev)
	return nextRev, err
}
