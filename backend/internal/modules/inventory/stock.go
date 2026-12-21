package inventory

import (
	"encoding/json"
	"math"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// The Inventory owner returns a single bounded snapshot, after its own scope check.
func (a Inventory) GetStoreItemStock(w http.ResponseWriter, r *http.Request, id int64, itemId int64) {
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

// ListStoreItemStockMovements rechecks the current owner and the cursor scope
// for every page; looking up the anchor never grants access to its stock.
func (a Inventory) ListStoreItemStockMovements(w http.ResponseWriter, r *http.Request, id int64, itemId int64, params httpapi.ListStoreItemStockMovementsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	before, valid := httpapi.ParseStrictInt64(json.Number(params.Before), 1, math.MaxInt64)
	if !valid || len(r.URL.Query()["before"]) != 1 || !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(itemId) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetOwnerStockMovements(r.Context(), catalogqueries.GetOwnerStockMovementsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, TargetItem: itemId, BeforeID: before,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var page httpapi.StockMovementPage
	if err := json.Unmarshal(raw, &page); err != nil || page.StoreId != id || page.ItemId != itemId ||
		page.StockId == uuid.Nil || page.Movements == nil || len(page.Movements) > 20 || (page.More && len(page.Movements) != 20) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, page)
}

// ListStoreItemStockReservations rechecks the current owner and the cursor scope
// for every page; looking up the anchor never grants access to its stock.
func (a Inventory) ListStoreItemStockReservations(w http.ResponseWriter, r *http.Request, id int64, itemId int64, params httpapi.ListStoreItemStockReservationsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	before, valid := httpapi.ParseStrictInt64(json.Number(params.Before), 1, 9007199254740991)
	if !valid || len(r.URL.Query()["before"]) != 1 || !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(itemId) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetOwnerStockReservations(r.Context(), catalogqueries.GetOwnerStockReservationsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, TargetItem: itemId, BeforeOrder: before,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var page httpapi.StockReservationPage
	if err := json.Unmarshal(raw, &page); err != nil || page.StoreId != id || page.ItemId != itemId ||
		page.StockId == uuid.Nil || page.Reservations == nil || len(page.Reservations) > 20 || (page.More && len(page.Reservations) != 20) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, page)
}
