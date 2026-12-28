package developer

import (
	"context"
	"encoding/json"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/developer/internal/queries"
)

var ErrAccessDenied = errors.New("developer: access denied")

// CredentialRecord is a redacted credential projection with no secret hash or plaintext.
type CredentialRecord struct {
	ID         int64      `json:"id"`
	OwnerScope string     `json:"ownerScope"`
	KeyPrefix  string     `json:"keyPrefix"`
	Scopes     []string   `json:"scopes"`
	State      string     `json:"state"`
	ExpiresAt  *time.Time `json:"expiresAt"`
	Revision   int64      `json:"revision"`
	CreatedAt  time.Time  `json:"createdAt"`
	RevokedAt  *time.Time `json:"revokedAt"`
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
	ID         int64      `json:"id"`
	OwnerScope string     `json:"owner_scope"`
	KeyPrefix  string     `json:"key_prefix"`
	Scopes     []string   `json:"scopes"`
	State      string     `json:"state"`
	ExpiresAt  *time.Time `json:"expires_at"`
	Revision   int64      `json:"revision"`
	CreatedAt  time.Time  `json:"created_at"`
	RevokedAt  *time.Time `json:"revoked_at"`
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

// Store reads authorized developer-administration projections from PostgreSQL.
type Store struct {
	queries *queries.Queries
}

func NewStore(db *pgxpool.Pool) *Store {
	return &Store{queries: queries.New(db)}
}

func mapPGError(err error) error {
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

var ErrConflict = errors.New("developer: revision conflict or invalid state")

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

func pgOptionalTime(t *time.Time) pgtype.Timestamptz {
	if t == nil {
		return pgtype.Timestamptz{}
	}
	return pgtype.Timestamptz{Time: *t, Valid: true}
}

func (s *Store) CreateCredential(ctx context.Context, subject uuid.UUID, ownerScope string, cred Credential, expiresAt *time.Time) (int64, error) {
	id, err := s.queries.CreateCredential(ctx, queries.CreateCredentialParams{
		Subject:          pgUUID(subject),
		TargetOwnerScope: ownerScope,
		TargetKeyPrefix:  cred.KeyPrefix,
		TargetSecretHash: cred.SecretHash,
		TargetScopes:     cred.Scopes,
		TargetExpiresAt:  pgOptionalTime(expiresAt),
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

func (s *Store) CreateWebhookEndpoint(ctx context.Context, subject uuid.UUID, ownerScope, destinationURL string, events []string, signingSecretHash string) (int64, error) {
	if _, err := ValidateWebhookDestination(destinationURL, false); err != nil {
		return 0, err
	}
	id, err := s.queries.CreateWebhookEndpoint(ctx, queries.CreateWebhookEndpointParams{
		Subject:                 pgUUID(subject),
		TargetOwnerScope:        ownerScope,
		TargetUrl:               destinationURL,
		TargetEvents:            events,
		TargetSigningSecretHash: signingSecretHash,
	})
	return id, mapPGError(err)
}

func (s *Store) ListCredentials(ctx context.Context, subject uuid.UUID, ownerScope *string) ([]CredentialRecord, error) {
	rawRows, err := s.queries.ListCredentials(ctx, queries.ListCredentialsParams{
		Subject:     pgUUID(subject),
		TargetScope: pgOptionalText(ownerScope),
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
			ID:         row.ID,
			OwnerScope: row.OwnerScope,
			KeyPrefix:  row.KeyPrefix,
			Scopes:     row.Scopes,
			State:      row.State,
			ExpiresAt:  row.ExpiresAt,
			Revision:   row.Revision,
			CreatedAt:  row.CreatedAt,
			RevokedAt:  row.RevokedAt,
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
