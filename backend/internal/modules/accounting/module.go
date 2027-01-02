package accounting

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/accounting/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type Accounting struct {
	db                   *pgxpool.Pool
	queries              *queries.Queries
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	requireOperator      func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New(
	db *pgxpool.Pool,
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool),
	requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool),
) *Accounting {
	return &Accounting{
		db:                   db,
		queries:              queries.New(db),
		requireLinkedSubject: requireLinkedSubject,
		requireOperator:      requireOperator,
	}
}

func (a Accounting) requireOperatorPermission(w http.ResponseWriter, r *http.Request, permKey string) (uuid.UUID, bool) {
	actor, ok := a.requireOperator(w, r)
	if !ok {
		return uuid.Nil, false
	}
	var allowed bool
	if err := a.db.QueryRow(r.Context(), "SELECT operators.has_permission($1, $2)", actor, permKey).Scan(&allowed); err != nil {
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return uuid.Nil, false
	}
	if !allowed {
		httpapi.WriteError(w, http.StatusForbidden)
		return uuid.Nil, false
	}
	return actor, true
}
