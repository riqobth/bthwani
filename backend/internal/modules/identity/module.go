package identity

import (
	"context"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/identity/internal/queries"
)

type Identity struct {
	queries     *queries.Queries
	identityURL string
	client      *http.Client
}

// AuthorizePlatformObservability checks the current independent grant and
// records the authorized read in the same database operation.
func (i *Identity) AuthorizePlatformObservability(ctx context.Context, subject uuid.UUID) (bool, error) {
	return i.queries.AuthorizePlatformObservability(ctx, pgtype.UUID{Bytes: subject, Valid: true})
}

func New(db *pgxpool.Pool, identityURL string, client *http.Client) *Identity {
	return &Identity{queries: queries.New(db), identityURL: identityURL, client: client}
}
