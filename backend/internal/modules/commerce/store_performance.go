package commerce

import (
	"encoding/json"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Commerce) GetStorePerformance(w http.ResponseWriter, r *http.Request, id int64, params httpapi.GetStorePerformanceParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !params.Days.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StorePerformance(r.Context(), commercequeries.StorePerformanceParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id, WindowDays: int32(params.Days),
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var performance httpapi.StorePerformance
	if json.Unmarshal(raw, &performance) != nil ||
		performance.StoreId != id ||
		int(performance.Days) != int(params.Days) ||
		performance.Until.Sub(performance.From) != time.Duration(int(params.Days))*24*time.Hour {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, performance)
}
