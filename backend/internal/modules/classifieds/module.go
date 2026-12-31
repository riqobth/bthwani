package classifieds

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/classifieds/internal/queries"
)

type Classifieds struct {
	queries              *queries.Queries
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	requireOperator      func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New(
	db *pgxpool.Pool,
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool),
	requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool),
) *Classifieds {
	return &Classifieds{
		queries:              queries.New(db),
		requireLinkedSubject: requireLinkedSubject,
		requireOperator:      requireOperator,
	}
}
