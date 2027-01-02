package shopping

import (
	"bytes"
	"context"
	"encoding/json"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/shopping/internal/queries"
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

type requestResultRowJSON struct {
	ID       int64 `json:"id"`
	State    State `json:"state"`
	Revision int64 `json:"revision"`
}

func decodeOptionalJSON[T any](raw []byte) (*T, error) {
	trimmed := bytes.TrimSpace(raw)
	if len(trimmed) == 0 || bytes.Equal(trimmed, []byte("null")) {
		return nil, nil
	}
	var out T
	if err := json.Unmarshal(trimmed, &out); err != nil {
		return nil, err
	}
	return &out, nil
}

func toCustomerRequestRecord(id int64, productURL, optionsText string, quantity int64, state string, acceptedQuoteRev pgtype.Int8, revision int64, createdAt, updatedAt pgtype.Timestamptz, quoteRaw, destRaw []byte, siteName string) (CustomerRequestRecord, error) {
	quote, err := decodeOptionalJSON[Quote](quoteRaw)
	if err != nil {
		return CustomerRequestRecord{}, err
	}
	dest, err := decodeOptionalJSON[Destination](destRaw)
	if err != nil {
		return CustomerRequestRecord{}, err
	}
	var sitePtr *string
	if siteName != "" {
		s := siteName
		sitePtr = &s
	}
	return CustomerRequestRecord{
		ID:               id,
		SiteName:         sitePtr,
		ProductURL:       productURL,
		OptionsText:      optionsText,
		Quantity:         quantity,
		State:            State(state),
		AcceptedQuoteRev: pgInt8Ptr(acceptedQuoteRev),
		Revision:         revision,
		CreatedAt:        createdAt.Time,
		UpdatedAt:        updatedAt.Time,
		Quote:            quote,
		Destination:      dest,
	}, nil
}

func (s *Store) ListCustomerRequests(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]CustomerRequestRecord, error) {
	rows, err := s.queries.ListCustomerRequests(ctx, queries.ListCustomerRequestsParams{
		Subject:  pgUUID(subject),
		BeforeID: pgOptionalInt8(beforeID),
	})
	if err != nil {
		return nil, err
	}
	out := make([]CustomerRequestRecord, 0, len(rows))
	for _, r := range rows {
		rec, err := toCustomerRequestRecord(r.ID, r.ProductUrl, r.OptionsText, r.Quantity, r.State, r.AcceptedQuoteRevision, r.Revision, r.CreatedAt, r.UpdatedAt, r.Quote, r.Destination, r.SiteName)
		if err != nil {
			return nil, err
		}
		out = append(out, rec)
	}
	return out, nil
}

func (s *Store) ListOperatorRequests(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]CustomerRequestRecord, error) {
	rows, err := s.queries.ListOperatorRequests(ctx, queries.ListOperatorRequestsParams{
		Subject:  pgUUID(subject),
		BeforeID: pgOptionalInt8(beforeID),
	})
	if err != nil {
		return nil, err
	}
	out := make([]CustomerRequestRecord, 0, len(rows))
	for _, r := range rows {
		rec, err := toCustomerRequestRecord(r.ID, r.ProductUrl, r.OptionsText, r.Quantity, r.State, r.AcceptedQuoteRevision, r.Revision, r.CreatedAt, r.UpdatedAt, r.Quote, r.Destination, r.SiteName)
		if err != nil {
			return nil, err
		}
		out = append(out, rec)
	}
	return out, nil
}

func (s *Store) CustomerRequestByKey(ctx context.Context, subject, key uuid.UUID) (CustomerRequestRecord, error) {
	r, err := s.queries.CustomerRequestByKey(ctx, queries.CustomerRequestByKeyParams{
		Subject:   pgUUID(subject),
		TargetKey: pgUUID(key),
	})
	if err != nil {
		return CustomerRequestRecord{}, err
	}
	return toCustomerRequestRecord(r.ID, r.ProductUrl, r.OptionsText, r.Quantity, r.State, r.AcceptedQuoteRevision, r.Revision, r.CreatedAt, r.UpdatedAt, r.Quote, r.Destination, r.SiteName)
}

func (s *Store) AttachDestination(ctx context.Context, subject uuid.UUID, id, revision int64, destination DestinationInput) (int64, error) {
	selection, err := json.Marshal(destination)
	if err != nil {
		return 0, err
	}
	return s.queries.AttachDestination(ctx, queries.AttachDestinationParams{
		Subject:          pgUUID(subject),
		Target:           id,
		ExpectedRevision: revision,
		Selection:        selection,
	})
}

func (s *Store) CancelRequest(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64) (int64, error) {
	return s.queries.CancelRequest(ctx, queries.CancelRequestParams{
		Subject:          pgUUID(subject),
		RequestID:        requestID,
		ExpectedRevision: expectedRevision,
	})
}

func (s *Store) IssueQuote(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64, q Quote) (int64, error) {
	if _, err := q.TotalMinor(); err != nil || q.EstimatedDeliveryAt == nil {
		if err == nil {
			err = ErrInvalidQuote
		}
		return 0, err
	}
	return s.queries.IssueQuote(ctx, queries.IssueQuoteParams{
		Subject:                pgUUID(subject),
		TargetRequestID:        requestID,
		ExpectedRevision:       expectedRevision,
		QuoteRevision:          q.Revision,
		Curr:                   q.Currency,
		ProductMinor:           q.ProductMinor,
		InternationalShipMinor: q.InternationalShipMinor,
		DutiesFeesMinor:        q.DutiesFeesMinor,
		LocalDeliveryMinor:     q.LocalDeliveryMinor,
		ExpiresAt:              pgtype.Timestamptz{Time: q.ExpiresAt, Valid: true},
		EstimatedDeliveryAt:    pgtype.Timestamptz{Time: *q.EstimatedDeliveryAt, Valid: true},
	})
}

func (s *Store) AcceptQuote(ctx context.Context, subject uuid.UUID, requestID, revision, quoteRevision int64, mode string, amount int64) (int64, error) {
	return s.queries.AcceptShoppingQuotePayment(ctx, queries.AcceptShoppingQuotePaymentParams{
		Subject: pgUUID(subject), RequestID: requestID, Revision: revision, QuoteRevision: quoteRevision, Mode: mode, Amount: amount})
}

func (s *Store) PayBalance(ctx context.Context, subject uuid.UUID, requestID, revision, amount int64) (int64, error) {
	return s.queries.PayShoppingBalance(ctx, queries.PayShoppingBalanceParams{
		Subject: pgUUID(subject), RequestID: requestID, Revision: revision, Amount: amount})
}

func (s *Store) CreateRequestForSite(ctx context.Context, subject, key uuid.UUID, productURL, optionsText string, quantity int64, destination DestinationInput, site int64) (RequestResult, error) {
	normalized, err := validateCreation(productURL, optionsText, quantity)
	if err != nil || key == uuid.Nil || site < 1 {
		return RequestResult{}, ErrInvalidRequest
	}
	destJSON, err := json.Marshal(destination)
	if err != nil {
		return RequestResult{}, err
	}
	raw, err := s.queries.CreateRequestForSite(ctx, queries.CreateRequestForSiteParams{
		Subject:     pgUUID(subject),
		TargetKey:   pgUUID(key),
		ProductUrl:  normalized,
		OptionsText: optionsText,
		Quantity:    quantity,
		Destination: destJSON,
		Site:        site,
	})
	if err != nil {
		return RequestResult{}, err
	}
	var row requestResultRowJSON
	if err := json.Unmarshal(raw, &row); err != nil {
		return RequestResult{}, err
	}
	return RequestResult{ID: row.ID, State: row.State, Revision: row.Revision}, nil
}
