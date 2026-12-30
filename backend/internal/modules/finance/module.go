package finance

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
)

type Finance struct {
	providerOrigin         string
	providerToken          string
	payoutToken            string
	providerClient         *http.Client
	queries                *queries.Queries
	requireLinkedSubject   func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	requireVerifiedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	requireOperator        func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New(db *pgxpool.Pool, requireLinkedSubject, requireVerifiedSubject, requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Finance {
	return &Finance{queries: queries.New(db), requireLinkedSubject: requireLinkedSubject, requireVerifiedSubject: requireVerifiedSubject, requireOperator: requireOperator}
}
