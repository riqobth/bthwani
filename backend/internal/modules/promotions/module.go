package promotions

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/promotions/internal/queries"
)

type Promotions struct {
	queries              *queries.Queries
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	requireOperator      func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New(db *pgxpool.Pool, requireLinkedSubject, requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Promotions {
	return &Promotions{
		queries:              queries.New(db),
		requireLinkedSubject: requireLinkedSubject,
		requireOperator:      requireOperator,
	}
}
