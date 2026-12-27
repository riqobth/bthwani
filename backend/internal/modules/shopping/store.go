package shopping

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// CustomerRequestRecord is the privacy-bounded Customer projection of a shopping request.
type CustomerRequestRecord struct {
	ID               int64        `json:"id"`
	SiteName         *string      `json:"siteName"`
	ProductURL       string       `json:"productUrl"`
	OptionsText      string       `json:"optionsText"`
	Quantity         int64        `json:"quantity"`
	State            State        `json:"state"`
	AcceptedQuoteRev *int64       `json:"acceptedQuoteRevision"`
	Revision         int64        `json:"revision"`
	CreatedAt        time.Time    `json:"createdAt"`
	UpdatedAt        time.Time    `json:"updatedAt"`
	Quote            *Quote       `json:"quote"`
	Destination      *Destination `json:"destination"`
}

// Destination is a captured request destination. Sourcing reads contain only
// the area and city fields. Customer reads include the private fields.
type Destination struct {
	ServiceAreaID   int64    `json:"serviceAreaId"`
	ServiceAreaName string   `json:"serviceAreaName"`
	CityID          int64    `json:"cityId"`
	CityName        string   `json:"cityName"`
	Address         string   `json:"address,omitempty"`
	RecipientName   string   `json:"recipientName,omitempty"`
	Latitude        *float64 `json:"latitude,omitempty"`
	Longitude       *float64 `json:"longitude,omitempty"`
}

type DestinationInput struct {
	Kind            string   `json:"kind"`
	AddressID       int64    `json:"addressId,omitempty"`
	AddressRevision string   `json:"addressRevision,omitempty"`
	ServiceAreaID   int64    `json:"serviceAreaId,omitempty"`
	Address         string   `json:"address,omitempty"`
	RecipientName   string   `json:"recipientName,omitempty"`
	Latitude        *float64 `json:"latitude,omitempty"`
	Longitude       *float64 `json:"longitude,omitempty"`
}

// RequestResult is the durable state returned by creation and its replays.
type RequestResult struct {
	ID       int64 `json:"id"`
	State    State `json:"state"`
	Revision int64 `json:"revision"`
}

// PurchaseRecord is visible only to authorized sourcing operators.
type PurchaseRecord struct {
	CommandID      uuid.UUID `json:"commandId"`
	Status         string    `json:"status"`
	ExternalRef    *string   `json:"externalRef"`
	DiagnosticCode *string   `json:"diagnosticCode"`
}

// HubRequest contains only the information needed to identify and receive a parcel.
type HubRequest struct {
	ID               int64       `json:"id"`
	ProductURL       string      `json:"productUrl"`
	OptionsText      string      `json:"optionsText"`
	Quantity         int64       `json:"quantity"`
	State            State       `json:"state"`
	Revision         int64       `json:"revision"`
	PurchaseRef      *string     `json:"purchaseRef"`
	PurchaseVerified bool        `json:"purchaseVerified"`
	Receipt          *HubReceipt `json:"receipt,omitempty"`
}

type HubReceipt struct {
	ConditionNote string    `json:"conditionNote"`
	ReceivedAt    time.Time `json:"receivedAt"`
	FromRevision  *int64    `json:"fromRevision"`
}

func (s *Store) OperatorPurchase(ctx context.Context, subject uuid.UUID, id int64) (PurchaseRecord, error) {
	var p PurchaseRecord
	err := s.db.QueryRow(ctx, `SELECT command_id,status,external_ref,diagnostic_code
		FROM shopping.operator_purchase($1,$2)`, subject, id).Scan(&p.CommandID, &p.Status, &p.ExternalRef, &p.DiagnosticCode)
	return p, err
}

func (s *Store) BeginPurchase(ctx context.Context, subject uuid.UUID, id, revision int64, command uuid.UUID) (int64, error) {
	var next int64
	err := s.db.QueryRow(ctx, `SELECT shopping.begin_purchase($1,$2,$3,$4)`, subject, id, revision, command).Scan(&next)
	return next, err
}

func (s *Store) RecordPurchaseOutcome(ctx context.Context, subject uuid.UUID, id, revision int64, command uuid.UUID, outcome PurchaseOutcome, ref, diagnostic *string) (int64, error) {
	var next int64
	err := s.db.QueryRow(ctx, `SELECT shopping.record_purchase_outcome($1,$2,$3,$4,$5,$6,$7)`,
		subject, id, revision, command, outcome, ref, diagnostic).Scan(&next)
	return next, err
}

// Store reads authorized assisted global shopping projections from PostgreSQL.
type Store struct {
	db *pgxpool.Pool
}

func NewStore(db *pgxpool.Pool) *Store {
	return &Store{db: db}
}

func (s *Store) ListCustomerRequests(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]CustomerRequestRecord, error) {
	return s.listRequests(ctx, `
		SELECT id, product_url, options_text, quantity, state, accepted_quote_revision, revision, created_at, updated_at
		, quote,destination,shopping.request_site_name($1,p.id) FROM shopping.list_customer_requests_with_destination($1, $2) p
	`, subject, beforeID)
}

func (s *Store) ListOperatorRequests(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]CustomerRequestRecord, error) {
	return s.listRequests(ctx, `
		SELECT id, product_url, options_text, quantity, state, accepted_quote_revision, revision, created_at, updated_at
		, quote,destination,shopping.request_site_name($1,p.id) FROM shopping.list_operator_requests($1, $2) p
	`, subject, beforeID)
}

func (s *Store) listRequests(ctx context.Context, query string, subject uuid.UUID, beforeID *int64) ([]CustomerRequestRecord, error) {
	rows, err := s.db.Query(ctx, query, subject, beforeID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var out []CustomerRequestRecord
	for rows.Next() {
		r, err := scanRequest(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, r)
	}
	return out, rows.Err()
}

func scanRequest(row pgx.Row) (CustomerRequestRecord, error) {
	var r CustomerRequestRecord
	err := row.Scan(&r.ID, &r.ProductURL, &r.OptionsText, &r.Quantity, &r.State, &r.AcceptedQuoteRev, &r.Revision, &r.CreatedAt, &r.UpdatedAt, &r.Quote, &r.Destination, &r.SiteName)
	return r, err
}

func (s *Store) CustomerRequestByKey(ctx context.Context, subject, key uuid.UUID) (CustomerRequestRecord, error) {
	return scanRequest(s.db.QueryRow(ctx, `
		SELECT id, product_url, options_text, quantity, state, accepted_quote_revision, revision, created_at, updated_at, quote,destination,shopping.request_site_name($1,p.id)
		FROM shopping.customer_request_with_destination_by_key($1, $2) p
	`, subject, key))
}

func (s *Store) AttachDestination(ctx context.Context, subject uuid.UUID, id, revision int64, destination DestinationInput) (int64, error) {
	var next int64
	err := s.db.QueryRow(ctx, `SELECT shopping.attach_destination($1,$2,$3,$4)`, subject, id, revision, destination).Scan(&next)
	return next, err
}

func (s *Store) CancelRequest(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64) (int64, error) {
	var nextRev int64
	err := s.db.QueryRow(ctx, `
		SELECT shopping.cancel_request($1, $2, $3)
	`, subject, requestID, expectedRevision).Scan(&nextRev)
	return nextRev, err
}

func (s *Store) IssueQuote(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64, q Quote) (int64, error) {
	if _, err := q.TotalMinor(); err != nil || q.EstimatedDeliveryAt == nil {
		if err == nil {
			err = ErrInvalidQuote
		}
		return 0, err
	}
	var nextRev int64
	err := s.db.QueryRow(ctx, `
		SELECT shopping.issue_quote_with_estimate($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
	`, subject, requestID, expectedRevision, q.Revision, q.Currency, q.ProductMinor, q.InternationalShipMinor, q.DutiesFeesMinor, q.LocalDeliveryMinor, q.ExpiresAt, q.EstimatedDeliveryAt).Scan(&nextRev)
	return nextRev, err
}

func (s *Store) AcceptQuote(ctx context.Context, subject uuid.UUID, requestID, expectedRevision, quoteRevision int64) (int64, error) {
	var nextRev int64
	err := s.db.QueryRow(ctx, `
		SELECT shopping.accept_quote($1, $2, $3, $4)
	`, subject, requestID, expectedRevision, quoteRevision).Scan(&nextRev)
	return nextRev, err
}

func (s *Store) RecordHubReceipt(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64, note string) (int64, error) {
	var nextRev int64
	err := s.db.QueryRow(ctx, `
		SELECT shopping.record_hub_receipt($1, $2, $3, $4)
	`, subject, requestID, expectedRevision, note).Scan(&nextRev)
	return nextRev, err
}

func (s *Store) ListHubRequests(ctx context.Context, subject uuid.UUID, before *int64) ([]HubRequest, error) {
	rows, err := s.db.Query(ctx, `SELECT id,product_url,options_text,quantity,state,revision,purchase_ref,
		condition_note,received_at,from_revision,purchase_verified FROM shopping.list_hub_requests($1,$2)`, subject, before)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]HubRequest, 0)
	for rows.Next() {
		var r HubRequest
		var note *string
		var received *time.Time
		var revision *int64
		if err := rows.Scan(&r.ID, &r.ProductURL, &r.OptionsText, &r.Quantity, &r.State, &r.Revision, &r.PurchaseRef,
			&note, &received, &revision, &r.PurchaseVerified); err != nil {
			return nil, err
		}
		if received != nil && note != nil {
			r.Receipt = &HubReceipt{*note, *received, revision}
		}
		out = append(out, r)
	}
	return out, rows.Err()
}

func (s *Store) CreateRequestForSite(ctx context.Context, subject, key uuid.UUID, productURL, optionsText string, quantity int64, destination DestinationInput, site int64) (RequestResult, error) {
	normalized, err := validateCreation(productURL, optionsText, quantity)
	if err != nil || key == uuid.Nil || site < 1 {
		return RequestResult{}, ErrInvalidRequest
	}
	var result RequestResult
	err = s.db.QueryRow(ctx, `SELECT id,state,revision FROM shopping.create_request_for_site($1,$2,$3,$4,$5,$6,$7)`, subject, key, normalized, optionsText, quantity, destination, site).Scan(&result.ID, &result.State, &result.Revision)
	return result, err
}

func (s *Store) ListSites(ctx context.Context, subject any, operator bool) ([]byte, error) {
	var data []byte
	err := s.db.QueryRow(ctx, "SELECT shopping.list_sites($1,$2)", subject, operator).Scan(&data)
	return data, err
}

func (s *Store) SaveSite(ctx context.Context, subject uuid.UUID, id int64, key, revision any, name, domain string, active bool) ([]byte, error) {
	var data []byte
	err := s.db.QueryRow(ctx, "SELECT shopping.save_site($1,$2,$3,$4,$5,$6,$7)", subject, id, key, revision, name, domain, active).Scan(&data)
	return data, err
}

func (s *Store) QueryGroupJSON(ctx context.Context, query string, args ...any) ([]byte, error) {
	var result []byte
	err := s.db.QueryRow(ctx, query, args...).Scan(&result)
	if err != nil {
		return nil, err
	}
	return result, nil
}
