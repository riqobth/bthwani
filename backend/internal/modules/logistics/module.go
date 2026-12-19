package logistics

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/logistics/internal/queries"
)

type Logistics struct {
	queries              *queries.Queries
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	requireOperator      func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New(db *pgxpool.Pool, requireLinkedSubject, requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Logistics {
	return &Logistics{
		queries:              queries.New(db),
		requireLinkedSubject: requireLinkedSubject,
		requireOperator:      requireOperator,
	}
}
