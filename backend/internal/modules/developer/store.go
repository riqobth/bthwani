package developer

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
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

// Store reads authorized developer-administration projections from PostgreSQL.
type Store struct {
	db *pgxpool.Pool
}

func NewStore(db *pgxpool.Pool) *Store {
	return &Store{db: db}
}

func mapPGError(err error) error {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		if pgErr.Code == "42501" {
			return ErrAccessDenied
		}
		if pgErr.Code == "PT409" {
			return ErrConflict
		}
	}
	return err
}

var ErrConflict = errors.New("developer: revision conflict or invalid state")

func (s *Store) CreateCredential(ctx context.Context, subject uuid.UUID, ownerScope string, cred Credential, expiresAt *time.Time) (int64, error) {
	var id int64
	err := s.db.QueryRow(ctx, `
		SELECT developer.create_credential($1, $2, $3, $4, $5, $6)
	`, subject, ownerScope, cred.KeyPrefix, cred.SecretHash, cred.Scopes, expiresAt).Scan(&id)
	return id, mapPGError(err)
}

func (s *Store) RevokeCredential(ctx context.Context, subject uuid.UUID, credentialID, expectedRevision int64) (int64, error) {
	var nextRev int64
	err := s.db.QueryRow(ctx, `
		SELECT developer.revoke_credential($1, $2, $3)
	`, subject, credentialID, expectedRevision).Scan(&nextRev)
	return nextRev, mapPGError(err)
}

func (s *Store) CreateWebhookEndpoint(ctx context.Context, subject uuid.UUID, ownerScope, destinationURL string, events []string, signingSecretHash string) (int64, error) {
	if _, err := ValidateWebhookDestination(destinationURL, false); err != nil {
		return 0, err
	}
	var id int64
	err := s.db.QueryRow(ctx, `
		SELECT developer.create_webhook_endpoint($1, $2, $3, $4, $5)
	`, subject, ownerScope, destinationURL, events, signingSecretHash).Scan(&id)
	return id, mapPGError(err)
}

func (s *Store) ListCredentials(ctx context.Context, subject uuid.UUID, ownerScope *string) ([]CredentialRecord, error) {
	rows, err := s.db.Query(ctx, `
		SELECT id, owner_scope, key_prefix, scopes, state, expires_at, revision, created_at, revoked_at
		FROM developer.list_credentials($1, $2)
	`, subject, ownerScope)
	if err != nil {
		return nil, mapPGError(err)
	}
	defer rows.Close()

	var out []CredentialRecord
	for rows.Next() {
		var r CredentialRecord
		if err := rows.Scan(&r.ID, &r.OwnerScope, &r.KeyPrefix, &r.Scopes, &r.State, &r.ExpiresAt, &r.Revision, &r.CreatedAt, &r.RevokedAt); err != nil {
			return nil, err
		}
		out = append(out, r)
	}
	return out, rows.Err()
}

func (s *Store) ListRedactedDeliveries(ctx context.Context, subject uuid.UUID, endpointID *int64, beforeID *int64) ([]DeliveryRecord, error) {
	rows, err := s.db.Query(ctx, `
		SELECT id, endpoint_id, event_id, event_type, attempt, status, http_status, diagnostic_code, next_retry_at, created_at, updated_at
		FROM developer.list_redacted_deliveries($1, $2, $3)
	`, subject, endpointID, beforeID)
	if err != nil {
		return nil, mapPGError(err)
	}
	defer rows.Close()

	var out []DeliveryRecord
	for rows.Next() {
		var r DeliveryRecord
		if err := rows.Scan(&r.ID, &r.EndpointID, &r.EventID, &r.EventType, &r.Attempt, &r.Status, &r.HTTPStatus, &r.DiagnosticCode, &r.NextRetryAt, &r.CreatedAt, &r.UpdatedAt); err != nil {
			return nil, err
		}
		if r.DiagnosticCode != nil {
			redacted := RedactDiagnostic(*r.DiagnosticCode)
			r.DiagnosticCode = &redacted
		}
		out = append(out, r)
	}
	return out, rows.Err()
}
