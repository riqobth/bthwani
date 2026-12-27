package finance

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
)

type Finance struct {
	providerOrigin       string
	providerToken        string
	payoutToken          string
	providerClient       *http.Client
	queries              *queries.Queries
	db                   *pgxpool.Pool
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	requireOperator      func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New(db *pgxpool.Pool, requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool), requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Finance {
	return &Finance{queries: queries.New(db), db: db, requireLinkedSubject: requireLinkedSubject, requireOperator: requireOperator}
}
