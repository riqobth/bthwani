package content

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/content/internal/queries"
)

type Content struct {
	queries                               *queries.Queries
	requireOperator, requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New(db *pgxpool.Pool, requireOperator, requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Content {
	return &Content{
		queries:              queries.New(db),
		requireOperator:      requireOperator,
		requireLinkedSubject: requireLinkedSubject,
	}
}
