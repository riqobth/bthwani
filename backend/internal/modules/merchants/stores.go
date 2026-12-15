package merchants

import (
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Merchants) ListStores(w http.ResponseWriter, r *http.Request) {
	person, ok := a.requirePersonID(w, r)
	if !ok {
		return
	}
	rows, err := a.queries.ListAccessibleStores(r.Context(), person)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.Store, 0, len(rows))
	for _, v := range rows {
		out = append(out, httpapi.Store{Id: v.ID, Name: v.Name})
	}
	httpapi.WriteJSON(w, 200, out)
}
func (a Merchants) GetStore(w http.ResponseWriter, r *http.Request, id int64) {
	person, ok := a.requirePersonID(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	v, err := a.queries.GetAccessibleStore(r.Context(), merchantsqueries.GetAccessibleStoreParams{PersonID: person, ID: id})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, httpapi.Store{Id: v.ID, Name: v.Name})
}
