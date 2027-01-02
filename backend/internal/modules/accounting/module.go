package accounting

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/accounting/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type Accounting struct {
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
	allowed, err := a.queries.HasOperatorPermission(r.Context(), queries.HasOperatorPermissionParams{
		Subject: toPGUUID(actor),
		PermKey: permKey,
	})
	if err != nil {
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return uuid.Nil, false
	}
	if !allowed {
		httpapi.WriteError(w, http.StatusForbidden)
		return uuid.Nil, false
	}
	return actor, true
}
