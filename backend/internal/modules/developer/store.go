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
	ID         int64
	OwnerScope string
	KeyPrefix  string
	Scopes     []string
	State      string
	ExpiresAt  *time.Time
	Revision   int64
	CreatedAt  time.Time
	RevokedAt  *time.Time
}

// DeliveryRecord is a redacted webhook delivery diagnostic projection.
type DeliveryRecord struct {
	ID             int64
	EndpointID     int64
	EventID        string
	EventType      string
	Attempt        int32
	Status         string
	HTTPStatus     *int32
	DiagnosticCode *string
	NextRetryAt    *time.Time
	CreatedAt      time.Time
	UpdatedAt      time.Time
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
	if errors.As(err, &pgErr) && pgErr.Code == "42501" {
		return ErrAccessDenied
	}
	return err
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
