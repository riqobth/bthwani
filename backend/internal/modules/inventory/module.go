package inventory

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
)

type Inventory struct {
	queries              *queries.Queries
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New(db *pgxpool.Pool, requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Inventory {
	return &Inventory{queries: queries.New(db), requireLinkedSubject: requireLinkedSubject}
}

func bundleUUID(id uuid.UUID) pgtype.UUID { return pgtype.UUID{Bytes: id, Valid: true} }
