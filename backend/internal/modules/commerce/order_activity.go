package commerce

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Commerce) GetStoreOrderActivity(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreOrderActivity(r.Context(), commercequeries.StoreOrderActivityParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var activity httpapi.StoreOrderActivity
	if json.Unmarshal(raw, &activity) != nil || activity.StoreId != id {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, activity)
}
