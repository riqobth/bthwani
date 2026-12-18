package fulfillment

import (
	"net/http"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type completedMission struct {
	OrderID     int64     `json:"orderId"`
	StoreID     int64     `json:"storeId"`
	CompletedAt time.Time `json:"completedAt"`
}

func (a Fulfillment) ListCaptainMissionHistory(w http.ResponseWriter, r *http.Request, params httpapi.ListCaptainMissionHistoryParams) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	before := pgtype.Int8{}
	if values, present := r.URL.Query()["before"]; present {
		if len(values) != 1 || params.Before == nil || !httpapi.ValidSafeID(*params.Before) ||
			values[0] != strconv.FormatInt(*params.Before, 10) {
			httpapi.WriteError(w, 400)
			return
		}
		before = pgtype.Int8{Int64: *params.Before, Valid: true}
	}
	rows, err := a.queries.CaptainMissionHistory(r.Context(), queries.CaptainMissionHistoryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Before: before,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	more := len(rows) > 20
	if more {
		rows = rows[:20]
	}
	items := make([]completedMission, 0, len(rows))
	for _, row := range rows {
		items = append(items, completedMission{row.OrderID, row.StoreID, row.CompletedAt.Time})
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, struct {
		Items []completedMission `json:"items"`
		More  bool               `json:"more"`
	}{items, more})
}
