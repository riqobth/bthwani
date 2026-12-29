package developer

import (
	"context"
	"encoding/json"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/developer/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var (
	ErrAccessDenied             = errors.New("developer: access denied")
	ErrConflict                 = errors.New("developer: revision conflict or invalid state")
	ErrCredentialPrefixConflict = errors.New("developer: credential prefix collision")
)

// CredentialRecord is a redacted credential projection with no secret hash or plaintext.
type CredentialRecord struct {
	ID            int64      `json:"id"`
	ReplacementID *int64     `json:"replacementId,omitempty"`
	OwnerScope    string     `json:"ownerScope"`
	KeyPrefix     string     `json:"keyPrefix"`
	Scopes        []string   `json:"scopes"`
	State         string     `json:"state"`
	ExpiresAt     *time.Time `json:"expiresAt"`
	Revision      int64      `json:"revision"`
	CreatedAt     time.Time  `json:"createdAt"`
	RevokedAt     *time.Time `json:"revokedAt"`
}

// RotatedCredential contains the non-secret replacement metadata.
type RotatedCredential struct {
	ID         int64    `json:"id"`
	OwnerScope string   `json:"ownerScope"`
	KeyPrefix  string   `json:"keyPrefix"`
	Scopes     []string `json:"scopes"`
	Revision   int64    `json:"revision"`
}

// WebhookEndpointRecord is a redacted webhook endpoint projection with no signing secret.
type WebhookEndpointRecord struct {
	ID             int64     `json:"id"`
	OwnerScope     string    `json:"ownerScope"`
	DestinationURL string    `json:"destinationUrl"`
	Events         []string  `json:"events"`
	State          string    `json:"state"`
	Revision       int64     `json:"revision"`
	CreatedAt      time.Time `json:"createdAt"`
	UpdatedAt      time.Time `json:"updatedAt"`
}

// DeliveryRecord is a redacted webhook delivery diagnostic projection.
type DeliveryRecord struct {
	ID             int64      `json:"id"`
	EndpointID     int64      `json:"endpointId"`
	EventID        string     `json:"eventId"`
	EventType      string     `json:"eventType"`
	Attempt        int32      `json:"attempt"`
	Status         string     `json:"status"`
	HTTPStatus     *int32     `json:"httpStatus"`
	DiagnosticCode *string    `json:"diagnosticCode"`
	NextRetryAt    *time.Time `json:"nextRetryAt"`
	CreatedAt      time.Time  `json:"createdAt"`
	UpdatedAt      time.Time  `json:"updatedAt"`
}

type credentialRowJSON struct {
	ReplacementID *int64     `json:"replacement_id"`
	ID            int64      `json:"id"`
	OwnerScope    string     `json:"owner_scope"`
	KeyPrefix     string     `json:"key_prefix"`
	Scopes        []string   `json:"scopes"`
	State         string     `json:"state"`
	ExpiresAt     *time.Time `json:"expires_at"`
	Revision      int64      `json:"revision"`
	CreatedAt     time.Time  `json:"created_at"`
	RevokedAt     *time.Time `json:"revoked_at"`
}

type apiCredentialLookupRowJSON struct {
	ID         int64      `json:"id"`
	OwnerScope string     `json:"owner_scope"`
	KeyPrefix  string     `json:"key_prefix"`
	SecretHash string     `json:"secret_hash"`
	Scopes     []string   `json:"scopes"`
	State      string     `json:"state"`
	ExpiresAt  *time.Time `json:"expires_at"`
	Revision   int64      `json:"revision"`
}

type webhookEndpointRowJSON struct {
	ID             int64     `json:"id"`
	OwnerScope     string    `json:"owner_scope"`
	DestinationURL string    `json:"destination_url"`
	Events         []string  `json:"events"`
	State          string    `json:"state"`
	Revision       int64     `json:"revision"`
	CreatedAt      time.Time `json:"created_at"`
	UpdatedAt      time.Time `json:"updated_at"`
}

type claimedDeliveryRowJSON struct {
	DeliveryID              int64           `json:"delivery_id"`
	EndpointID              int64           `json:"endpoint_id"`
	DestinationURL          string          `json:"destination_url"`
	SigningSecretCiphertext string          `json:"signing_secret_ciphertext"`
	EventID                 string          `json:"event_id"`
	EventType               string          `json:"event_type"`
	Attempt                 int             `json:"attempt"`
	Payload                 json.RawMessage `json:"payload"`
}

type deliveryRowJSON struct {
	ID             int64      `json:"id"`
	EndpointID     int64      `json:"endpoint_id"`
	EventID        string     `json:"event_id"`
	EventType      string     `json:"event_type"`
	Attempt        int32      `json:"attempt"`
	Status         string     `json:"status"`
	HTTPStatus     *int32     `json:"http_status"`
	DiagnosticCode *string    `json:"diagnostic_code"`
	NextRetryAt    *time.Time `json:"next_retry_at"`
	CreatedAt      time.Time  `json:"created_at"`
	UpdatedAt      time.Time  `json:"updated_at"`
}

// Store reads and writes authorized developer-administration projections in PostgreSQL.
type Store struct {
	queries           *queries.Queries
	allowLoopbackHTTP bool
}

func NewStore(db *pgxpool.Pool) *Store {
	return &Store{queries: queries.New(db)}
}

func (s *Store) WithAllowLoopbackHTTP(allow bool) *Store {
	s.allowLoopbackHTTP = allow
	return s
}

func mapPGError(err error) error {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "23505" && pgErr.ConstraintName == "api_credentials_key_prefix_key" {
		return ErrCredentialPrefixConflict
	}
	if code, ok := httpapi.PGErrorCode(err); ok {
		if code == "42501" {
			return ErrAccessDenied
		}
		if code == "PT409" {
			return ErrConflict
		}
	}
	return err
}

func pgUUID(id uuid.UUID) pgtype.UUID {
	return pgtype.UUID{Bytes: id, Valid: true}
}

func pgOptionalText(s *string) pgtype.Text {
	if s == nil {
		return pgtype.Text{}
	}
	return pgtype.Text{String: *s, Valid: true}
}

func pgOptionalInt8(n *int64) pgtype.Int8 {
	if n == nil {
		return pgtype.Int8{}
	}
	return pgtype.Int8{Int64: *n, Valid: true}
}

func pgOptionalInt4FromInt(n int) pgtype.Int4 {
	if n == 0 {
		return pgtype.Int4{}
	}
	return pgtype.Int4{Int32: int32(n), Valid: true}
}

func pgOptionalTime(t *time.Time) pgtype.Timestamptz {
	if t == nil {
		return pgtype.Timestamptz{}
	}
	return pgtype.Timestamptz{Time: *t, Valid: true}
}

func (s *Store) CreateCredential(ctx context.Context, subject, requestID uuid.UUID, ownerScope string, cred Credential, expiresAt *time.Time) (int64, error) {
	id, err := s.queries.CreateCredentialRequest(ctx, queries.CreateCredentialRequestParams{
		Subject: pgUUID(subject), RequestID: pgUUID(requestID), OwnerScope: ownerScope,
		NewPrefix: cred.KeyPrefix, NewHash: cred.SecretHash, Scopes: cred.Scopes, ExpiresAt: pgOptionalTime(expiresAt),
	})
	return id, mapPGError(err)
}

func (s *Store) RevokeCredential(ctx context.Context, subject uuid.UUID, credentialID, expectedRevision int64) (int64, error) {
	nextRev, err := s.queries.RevokeCredential(ctx, queries.RevokeCredentialParams{
		Subject:          pgUUID(subject),
		CredentialID:     credentialID,
		ExpectedRevision: expectedRevision,
	})
	return nextRev, mapPGError(err)
}

func (s *Store) RotateCredential(ctx context.Context, subject uuid.UUID, credentialID, expectedRevision int64, cred Credential) (RotatedCredential, error) {
	raw, err := s.queries.RotateCredential(ctx, queries.RotateCredentialParams{
		Subject: pgUUID(subject), CredentialID: credentialID, ExpectedRevision: expectedRevision,
		NewPrefix: cred.KeyPrefix, NewHash: cred.SecretHash,
	})
	if err != nil {
		return RotatedCredential{}, mapPGError(err)
	}
	var result RotatedCredential
	err = json.Unmarshal(raw, &result)
	return result, err
}

func (s *Store) LookupAPICredential(ctx context.Context, keyPrefix string) (APICredentialRecord, error) {
	raw, err := s.queries.LookupAPICredential(ctx, keyPrefix)
	if err != nil {
		return APICredentialRecord{}, mapPGError(err)
	}
	var row apiCredentialLookupRowJSON
	if err := json.Unmarshal(raw, &row); err != nil {
		return APICredentialRecord{}, err
	}
	return APICredentialRecord{
		ID:         row.ID,
		OwnerScope: row.OwnerScope,
		KeyPrefix:  row.KeyPrefix,
		SecretHash: row.SecretHash,
		Scopes:     row.Scopes,
		State:      row.State,
		ExpiresAt:  row.ExpiresAt,
		Revision:   row.Revision,
	}, nil
}

func (s *Store) CreateWebhookEndpoint(ctx context.Context, subject, requestID uuid.UUID, ownerScope, destinationURL string, events []string, signingSecretHash, signingSecretCiphertext string) (int64, error) {
	if _, err := ValidateWebhookDestination(destinationURL, s.allowLoopbackHTTP); err != nil {
		return 0, err
	}
	id, err := s.queries.CreateWebhookRequest(ctx, queries.CreateWebhookRequestParams{
		Subject: pgUUID(subject), RequestID: pgUUID(requestID), OwnerScope: ownerScope,
		DestinationUrl: destinationURL, Events: events, SecretHash: signingSecretHash, SecretCiphertext: signingSecretCiphertext,
	})
	return id, mapPGError(err)
}

func (s *Store) ListWebhookEndpoints(ctx context.Context, subject uuid.UUID, ownerScope *string, before *int64) ([]WebhookEndpointRecord, error) {
	rawRows, err := s.queries.ListWebhookEndpoints(ctx, queries.ListWebhookEndpointsParams{
		Subject:     pgUUID(subject),
		TargetScope: pgOptionalText(ownerScope),
		BeforeID:    pgOptionalInt8(before),
	})
	if err != nil {
		return nil, mapPGError(err)
	}
	var out []WebhookEndpointRecord
	for _, raw := range rawRows {
		var row webhookEndpointRowJSON
		if err := json.Unmarshal(raw, &row); err != nil {
			return nil, err
		}
		out = append(out, WebhookEndpointRecord{
			ID:             row.ID,
			OwnerScope:     row.OwnerScope,
			DestinationURL: row.DestinationURL,
			Events:         row.Events,
			State:          row.State,
			Revision:       row.Revision,
			CreatedAt:      row.CreatedAt,
			UpdatedAt:      row.UpdatedAt,
		})
	}
	return out, nil
}

func (s *Store) RevokeWebhookEndpoint(ctx context.Context, subject uuid.UUID, endpointID, expectedRevision int64) (int64, error) {
	nextRev, err := s.queries.RevokeWebhookEndpoint(ctx, queries.RevokeWebhookEndpointParams{
		Subject:          pgUUID(subject),
		EndpointID:       endpointID,
		ExpectedRevision: expectedRevision,
	})
	return nextRev, mapPGError(err)
}

func (s *Store) EnqueueWebhookDelivery(ctx context.Context, ownerScope, eventID, eventType string, payload []byte) (int32, error) {
	return s.queries.EnqueueWebhookDelivery(ctx, queries.EnqueueWebhookDeliveryParams{
		TargetOwnerScope: ownerScope,
		TargetEventID:    eventID,
		TargetEventType:  eventType,
		TargetPayload:    payload,
	})
}

func (s *Store) ClaimPendingWebhookDeliveries(ctx context.Context, claimID uuid.UUID, batchLimit, leaseSeconds int32) ([]ClaimedDelivery, error) {
	rawRows, err := s.queries.ClaimPendingWebhookDeliveries(ctx, queries.ClaimPendingWebhookDeliveriesParams{
		ClaimID:      pgUUID(claimID),
		BatchLimit:   batchLimit,
		LeaseSeconds: leaseSeconds,
	})
	if err != nil {
		return nil, mapPGError(err)
	}
	out := make([]ClaimedDelivery, 0, len(rawRows))
	for _, raw := range rawRows {
		var row claimedDeliveryRowJSON
		if err := json.Unmarshal(raw, &row); err != nil {
			return nil, err
		}
		out = append(out, ClaimedDelivery{
			DeliveryID:              row.DeliveryID,
			EndpointID:              row.EndpointID,
			DestinationURL:          row.DestinationURL,
			SigningSecretCiphertext: row.SigningSecretCiphertext,
			EventID:                 row.EventID,
			EventType:               row.EventType,
			Attempt:                 row.Attempt,
			Payload:                 row.Payload,
		})
	}
	return out, nil
}

func (s *Store) WebhookDispatchAllowed(ctx context.Context, deliveryID int64, claimID uuid.UUID) (bool, error) {
	allowed, err := s.queries.WebhookDispatchAllowed(ctx, queries.WebhookDispatchAllowedParams{
		DeliveryID: deliveryID, ExpectedClaim: pgUUID(claimID),
	})
	return allowed, mapPGError(err)
}

func (s *Store) RecordWebhookDeliveryResult(ctx context.Context, deliveryID int64, claimID uuid.UUID, result DeliveryResult) error {
	var diag *string
	if result.DiagnosticCode != "" {
		redacted := RedactDiagnostic(result.DiagnosticCode)
		diag = &redacted
	}
	return mapPGError(s.queries.RecordWebhookDeliveryResult(ctx, queries.RecordWebhookDeliveryResultParams{
		DeliveryID:        deliveryID,
		ExpectedClaim:     pgUUID(claimID),
		NewStatus:         string(result.Status),
		NewHttpStatus:     pgOptionalInt4FromInt(result.HTTPStatus),
		NewDiagnosticCode: pgOptionalText(diag),
		NextAttemptAt:     pgOptionalTime(result.NextRetryAt),
	}))
}

func (s *Store) ListCredentials(ctx context.Context, subject uuid.UUID, ownerScope *string, before, target *int64) ([]CredentialRecord, error) {
	rawRows, err := s.queries.ListCredentials(ctx, queries.ListCredentialsParams{
		Subject:     pgUUID(subject),
		TargetScope: pgOptionalText(ownerScope),
		BeforeID:    pgOptionalInt8(before), TargetID: pgOptionalInt8(target),
	})
	if err != nil {
		return nil, mapPGError(err)
	}
	var out []CredentialRecord
	for _, raw := range rawRows {
		var row credentialRowJSON
		if err := json.Unmarshal(raw, &row); err != nil {
			return nil, err
		}
		out = append(out, CredentialRecord{
			ID:            row.ID,
			ReplacementID: row.ReplacementID,
			OwnerScope:    row.OwnerScope,
			KeyPrefix:     row.KeyPrefix,
			Scopes:        row.Scopes,
			State:         row.State,
			ExpiresAt:     row.ExpiresAt,
			Revision:      row.Revision,
			CreatedAt:     row.CreatedAt,
			RevokedAt:     row.RevokedAt,
		})
	}
	return out, nil
}

func (s *Store) ListRedactedDeliveries(ctx context.Context, subject uuid.UUID, endpointID *int64, beforeID *int64) ([]DeliveryRecord, error) {
	rawRows, err := s.queries.ListRedactedDeliveries(ctx, queries.ListRedactedDeliveriesParams{
		Subject:        pgUUID(subject),
		TargetEndpoint: pgOptionalInt8(endpointID),
		BeforeID:       pgOptionalInt8(beforeID),
	})
	if err != nil {
		return nil, mapPGError(err)
	}
	var out []DeliveryRecord
	for _, raw := range rawRows {
		var row deliveryRowJSON
		if err := json.Unmarshal(raw, &row); err != nil {
			return nil, err
		}
		r := DeliveryRecord{
			ID:             row.ID,
			EndpointID:     row.EndpointID,
			EventID:        row.EventID,
			EventType:      row.EventType,
			Attempt:        row.Attempt,
			Status:         row.Status,
			HTTPStatus:     row.HTTPStatus,
			DiagnosticCode: row.DiagnosticCode,
			NextRetryAt:    row.NextRetryAt,
			CreatedAt:      row.CreatedAt,
			UpdatedAt:      row.UpdatedAt,
		}
		if r.DiagnosticCode != nil {
			redacted := RedactDiagnostic(*r.DiagnosticCode)
			r.DiagnosticCode = &redacted
		}
		out = append(out, r)
	}
	return out, nil
}

func (s *Store) ResolveManagementRequest(ctx context.Context, subject, requestID uuid.UUID, kind string, abandon bool) (json.RawMessage, error) {
	raw, err := s.queries.ResolveManagementRequest(ctx, queries.ResolveManagementRequestParams{
		Subject: pgUUID(subject), RequestID: pgUUID(requestID), RequestKind: kind, Abandon: abandon,
	})
	return json.RawMessage(raw), mapPGError(err)
}
