package identity

import (
	"net/http"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/identity/internal/queries"
)

type Identity struct {
	queries     *queries.Queries
	identityURL string
	client      *http.Client
}

func New(db *pgxpool.Pool, identityURL string, client *http.Client) *Identity {
	return &Identity{queries: queries.New(db), identityURL: identityURL, client: client}
}
