package catalog

import (
	"encoding/json"
	"github.com/jackc/pgx/v5/pgtype"
	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"net/http"
)

// The Inventory owner returns a single bounded snapshot, after its own scope check.
func (a Catalog) GetStoreItemStock(w http.ResponseWriter, r *http.Request, id int64, itemId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(itemId) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetOwnerStockDetail(r.Context(), catalogqueries.GetOwnerStockDetailParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, TargetItem: itemId,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var detail httpapi.StockDetail
	if err := json.Unmarshal(raw, &detail); err != nil || detail.StoreId != id || detail.ItemId != itemId {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, detail)
}
