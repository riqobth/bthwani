package reservations

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/reservations/internal/queries"
)

type Reservations struct {
	queries              *queries.Queries
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New(db *pgxpool.Pool, requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Reservations {
	return &Reservations{queries: queries.New(db), requireLinkedSubject: requireLinkedSubject}
}
