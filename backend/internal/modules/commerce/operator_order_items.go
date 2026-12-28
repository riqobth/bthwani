package commerce

import (
	"encoding/json"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// GetOperatorOrderItems reads the purchase snapshot after checking current access.
func (a Commerce) GetOperatorOrderItems(w http.ResponseWriter, r *http.Request, id int64) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || r.URL.RawQuery != "" {
		httpapi.WriteError(w, 400)
		return
	}
	row, err := a.queries.OperatorOrderItems(r.Context(), id)
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var items []httpapi.OrderLineItem
	if row.ID != id || json.Unmarshal(row.Items, &items) != nil || len(items) == 0 || len(items) > 50 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, item := range items {
		if !httpapi.ValidSafeID(item.ItemId) || item.Title == "" || item.Unit == "" || item.Quantity < 1 ||
			item.UnitPriceMinor < 0 || item.LineTotalMinor < 0 || item.UnitPriceMinor > 9007199254740991 || item.LineTotalMinor > 9007199254740991 {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, httpapi.OperatorOrderItems{OrderId: id, Items: items})
}
