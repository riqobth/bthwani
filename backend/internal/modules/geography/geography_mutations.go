package geography

import (
	"context"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/modules/geography/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// Keep the mutation and its exact readback under the same row locks.
// The only successful response follows a successful transaction commit.
func mutateGeography[T any](a Geography, w http.ResponseWriter, r *http.Request, fn func(context.Context, *queries.Queries) (T, int64, error)) {
	ctx := r.Context()
	tx, err := a.db.Begin(ctx)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	defer tx.Rollback(ctx)
	body, code, err := fn(ctx, a.queries.WithTx(tx))
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if code <= 0 {
		writeMutationError(w, code)
		return
	}
	if err := tx.Commit(ctx); err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, body)
}

func writeMutationError(w http.ResponseWriter, code int64) {
	switch code {
	case -1:
		httpapi.WriteError(w, 400)
	case -2:
		httpapi.WriteError(w, 403)
	case -3:
		httpapi.WriteError(w, 409)
	case -4:
		httpapi.WriteError(w, 409)
	default:
		httpapi.WriteError(w, 404)
	}
}
