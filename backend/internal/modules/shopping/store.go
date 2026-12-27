package shopping

import (
	"bytes"
	"context"
	"encoding/json"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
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

type purchaseRowJSON struct {
	CommandID      uuid.UUID `json:"command_id"`
	Status         string    `json:"status"`
	ExternalRef    *string   `json:"external_ref"`
	DiagnosticCode *string   `json:"diagnostic_code"`
}

type requestResultRowJSON struct {
	ID       int64 `json:"id"`
	State    State `json:"state"`
	Revision int64 `json:"revision"`
}

func pgUUID(id uuid.UUID) pgtype.UUID {
	return pgtype.UUID{Bytes: id, Valid: true}
}

func pgOptionalUUID(v any) pgtype.UUID {
	if id, ok := v.(uuid.UUID); ok && id != uuid.Nil {
		return pgUUID(id)
	}
	return pgtype.UUID{}
}

func pgOptionalInt8(n *int64) pgtype.Int8 {
	if n == nil {
		return pgtype.Int8{}
	}
	return pgtype.Int8{Int64: *n, Valid: true}
}

func pgOptionalInt8Any(v any) pgtype.Int8 {
	if n, ok := v.(int64); ok {
		return pgtype.Int8{Int64: n, Valid: true}
	}
	return pgtype.Int8{}
}

func pgOptionalText(s *string) pgtype.Text {
	if s == nil {
		return pgtype.Text{}
	}
	return pgtype.Text{String: *s, Valid: true}
}

func pgTextPtr(t pgtype.Text) *string {
	if !t.Valid {
		return nil
	}
	v := t.String
	return &v
}

func pgInt8Ptr(n pgtype.Int8) *int64 {
	if !n.Valid {
		return nil
	}
	v := n.Int64
	return &v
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

// Store reads authorized assisted global shopping projections from PostgreSQL.
type Store struct {
	queries *queries.Queries
}

func NewStore(db *pgxpool.Pool) *Store {
	return &Store{queries: queries.New(db)}
}

func (s *Store) OperatorPurchase(ctx context.Context, subject uuid.UUID, id int64) (PurchaseRecord, error) {
	raw, err := s.queries.OperatorPurchase(ctx, queries.OperatorPurchaseParams{
		Subject:         pgUUID(subject),
		TargetRequestID: id,
	})
	if err != nil {
		return PurchaseRecord{}, err
	}
	var row purchaseRowJSON
	if err := json.Unmarshal(raw, &row); err != nil {
		return PurchaseRecord{}, err
	}
	return PurchaseRecord{
		CommandID:      row.CommandID,
		Status:         row.Status,
		ExternalRef:    row.ExternalRef,
		DiagnosticCode: row.DiagnosticCode,
	}, nil
}

func (s *Store) BeginPurchase(ctx context.Context, subject uuid.UUID, id, revision int64, command uuid.UUID) (int64, error) {
	return s.queries.BeginPurchase(ctx, queries.BeginPurchaseParams{
		Subject:          pgUUID(subject),
		TargetRequestID:  id,
		ExpectedRevision: revision,
		TargetCommandID:  pgUUID(command),
	})
}

func (s *Store) RecordPurchaseOutcome(ctx context.Context, subject uuid.UUID, id, revision int64, command uuid.UUID, outcome PurchaseOutcome, ref, diagnostic *string) (int64, error) {
	return s.queries.RecordPurchaseOutcome(ctx, queries.RecordPurchaseOutcomeParams{
		Subject:          pgUUID(subject),
		TargetRequestID:  id,
		ExpectedRevision: revision,
		TargetCommandID:  pgUUID(command),
		Outcome:          string(outcome),
		ExtRef:           pgOptionalText(ref),
		Diag:             pgOptionalText(diagnostic),
	})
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

func (s *Store) AcceptQuote(ctx context.Context, subject uuid.UUID, requestID, expectedRevision, quoteRevision int64) (int64, error) {
	return s.queries.AcceptQuote(ctx, queries.AcceptQuoteParams{
		Subject:             pgUUID(subject),
		TargetRequestID:     requestID,
		ExpectedRevision:    expectedRevision,
		TargetQuoteRevision: quoteRevision,
	})
}

func (s *Store) RecordHubReceipt(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64, note string) (int64, error) {
	return s.queries.RecordHubReceipt(ctx, queries.RecordHubReceiptParams{
		Subject:          pgUUID(subject),
		TargetRequestID:  requestID,
		ExpectedRevision: expectedRevision,
		Note:             note,
	})
}

func (s *Store) ListHubRequests(ctx context.Context, subject uuid.UUID, before *int64) ([]HubRequest, error) {
	rows, err := s.queries.ListHubRequests(ctx, queries.ListHubRequestsParams{
		Subject:  pgUUID(subject),
		BeforeID: pgOptionalInt8(before),
	})
	if err != nil {
		return nil, err
	}
	out := make([]HubRequest, 0, len(rows))
	for _, row := range rows {
		r := HubRequest{
			ID:               row.ID,
			ProductURL:       row.ProductUrl,
			OptionsText:      row.OptionsText,
			Quantity:         row.Quantity,
			State:            State(row.State),
			Revision:         row.Revision,
			PurchaseRef:      pgTextPtr(row.PurchaseRef),
			PurchaseVerified: row.PurchaseVerified,
		}
		if row.ReceivedAt.Valid && row.ConditionNote.Valid {
			r.Receipt = &HubReceipt{
				ConditionNote: row.ConditionNote.String,
				ReceivedAt:    row.ReceivedAt.Time,
				FromRevision:  pgInt8Ptr(row.FromRevision),
			}
		}
		out = append(out, r)
	}
	return out, nil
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

func (s *Store) ListSites(ctx context.Context, subject any, operator bool) ([]byte, error) {
	return s.queries.ListSites(ctx, queries.ListSitesParams{
		Subject:         pgOptionalUUID(subject),
		IncludeInactive: operator,
	})
}

func (s *Store) SaveSite(ctx context.Context, subject uuid.UUID, id int64, key, revision any, name, domain string, active bool) ([]byte, error) {
	return s.queries.SaveSite(ctx, queries.SaveSiteParams{
		Subject:          pgUUID(subject),
		Target:           id,
		TargetKey:        pgOptionalUUID(key),
		ExpectedRevision: pgOptionalInt8Any(revision),
		Name:             name,
		Domain:           domain,
		Enabled:          active,
	})
}

func (s *Store) ListGroupCandidates(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error) {
	return s.queries.ListGroupCandidates(ctx, queries.ListGroupCandidatesParams{
		Subject:  pgUUID(subject),
		BeforeID: pgOptionalInt8(beforeID),
	})
}

func (s *Store) ListGroupReadyRequests(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error) {
	return s.queries.ListGroupReadyRequests(ctx, queries.ListGroupReadyRequestsParams{
		Subject:  pgUUID(subject),
		BeforeID: pgOptionalInt8(beforeID),
	})
}

func (s *Store) ListGroups(ctx context.Context, subject uuid.UUID, audience string, beforeID *int64) ([]byte, error) {
	return s.queries.ListGroups(ctx, queries.ListGroupsParams{
		Subject:  pgUUID(subject),
		Audience: audience,
		BeforeID: pgOptionalInt8(beforeID),
	})
}

func (s *Store) CreateGroup(ctx context.Context, subject, key uuid.UUID, captain, vehicle, selectionRev, identityRev int64, requests []byte) ([]byte, error) {
	return s.queries.CreateGroup(ctx, queries.CreateGroupParams{
		Subject:      pgUUID(subject),
		TargetKey:    pgUUID(key),
		Captain:      captain,
		Vehicle:      vehicle,
		SelectionRev: selectionRev,
		IdentityRev:  identityRev,
		Requests:     requests,
	})
}

func (s *Store) RespondGroup(ctx context.Context, subject, key uuid.UUID, id, expectedRev int64, action string) ([]byte, error) {
	return s.queries.RespondGroup(ctx, queries.RespondGroupParams{
		Subject:   pgUUID(subject),
		TargetKey: pgUUID(key),
		Target:    id,
		Expected:  expectedRev,
		Action:    action,
	})
}

func (s *Store) CancelGroupItem(ctx context.Context, subject, key uuid.UUID, id, requestID, expectedGroup, expectedItem int64) ([]byte, error) {
	return s.queries.CancelGroupItem(ctx, queries.CancelGroupItemParams{
		Subject:       pgUUID(subject),
		TargetKey:     pgUUID(key),
		Target:        id,
		Request:       requestID,
		ExpectedGroup: expectedGroup,
		ExpectedItem:  expectedItem,
	})
}

func (s *Store) ActGroupItem(ctx context.Context, subject, key uuid.UUID, id, requestID, expectedGroup, expectedItem int64, action string, note *string) ([]byte, error) {
	return s.queries.ActGroupItem(ctx, queries.ActGroupItemParams{
		Subject:       pgUUID(subject),
		TargetKey:     pgUUID(key),
		Target:        id,
		Request:       requestID,
		ExpectedGroup: expectedGroup,
		ExpectedItem:  expectedItem,
		Action:        action,
		Note:          pgOptionalText(note),
	})
}

func (s *Store) CaptainGroupItemDetails(ctx context.Context, subject uuid.UUID, id, requestID int64) ([]byte, error) {
	return s.queries.CaptainGroupItemDetails(ctx, queries.CaptainGroupItemDetailsParams{
		Subject: pgUUID(subject),
		Target:  id,
		Request: requestID,
	})
}

func (s *Store) ConfirmGroupDelivery(ctx context.Context, subject, key uuid.UUID, id, requestID, expectedItem int64, proof string) ([]byte, error) {
	return s.queries.ConfirmGroupDelivery(ctx, queries.ConfirmGroupDeliveryParams{
		Subject:      pgUUID(subject),
		TargetKey:    pgUUID(key),
		Target:       id,
		Request:      requestID,
		ExpectedItem: expectedItem,
		Proof:        proof,
	})
}

func (s *Store) CustomerGroupDeliveries(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error) {
	return s.queries.CustomerGroupDeliveries(ctx, queries.CustomerGroupDeliveriesParams{
		Subject:  pgUUID(subject),
		BeforeID: pgOptionalInt8(beforeID),
	})
}

func (s *Store) ListGroupHubItems(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error) {
	return s.queries.ListGroupHubItems(ctx, queries.ListGroupHubItemsParams{
		Subject:  pgUUID(subject),
		BeforeID: pgOptionalInt8(beforeID),
	})
}

func (s *Store) ListLegacyGroups(ctx context.Context, subject uuid.UUID) ([]byte, error) {
	return s.queries.ListLegacyGroups(ctx, pgUUID(subject))
}

func (s *Store) ResolveLegacyGroup(ctx context.Context, subject, key uuid.UUID, id, expectedRev int64, note string) ([]byte, error) {
	return s.queries.ResolveLegacyGroup(ctx, queries.ResolveLegacyGroupParams{
		Subject:   pgUUID(subject),
		TargetKey: pgUUID(key),
		Target:    id,
		Expected:  expectedRev,
		Note:      note,
	})
}

func (s *Store) ConfirmLegacyDelivery(ctx context.Context, subject, key uuid.UUID, id, expectedRev int64) ([]byte, error) {
	return s.queries.ConfirmLegacyDelivery(ctx, queries.ConfirmLegacyDeliveryParams{
		Subject:   pgUUID(subject),
		TargetKey: pgUUID(key),
		Target:    id,
		Expected:  expectedRev,
	})
}
