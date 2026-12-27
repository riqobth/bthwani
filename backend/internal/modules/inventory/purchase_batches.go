package inventory

import (
	"bytes"
	"encoding/json"
	"io"
	"math"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validPurchaseBatch(b httpapi.PurchaseBatch, store int64) bool {
	if b.Id == uuid.Nil || b.RequestId == uuid.Nil || b.SupplierId == uuid.Nil || b.StoreId != store ||
		!httpapi.ValidTextField(b.Supplier, 120) || b.Supplier == "" || len(b.Lines) < 1 || len(b.Lines) > 50 {
		return false
	}
	items := map[int64]bool{}
	orders := map[uuid.UUID]bool{}
	for _, l := range b.Lines {
		if !httpapi.ValidSafeID(l.ItemId) || l.OrderId == uuid.Nil || l.StockId == uuid.Nil || l.Quantity < 1 || l.Received < 0 ||
			l.Received > l.Quantity || l.Unit == "" || !httpapi.ValidTextField(l.Unit, 40) || items[l.ItemId] || orders[l.OrderId] {
			return false
		}
		items[l.ItemId] = true
		orders[l.OrderId] = true
	}
	return true
}

func (a Inventory) CreateStorePurchaseBatch(w http.ResponseWriter, r *http.Request, store int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	rawBody, err := io.ReadAll(io.LimitReader(r.Body, 32769))
	if err != nil || len(rawBody) > 32768 {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(bytes.NewReader(rawBody), 32768, "requestId", "supplierId", "lines")
	request, rok := httpapi.ParseCanonicalUUID(fields["requestId"])
	supplier, sok := httpapi.ParseCanonicalUUID(fields["supplierId"])
	var input struct {
		Lines []json.RawMessage `json:"lines"`
	}
	if !ok || !rok || !sok || json.Unmarshal(rawBody, &input) != nil || len(input.Lines) < 1 || len(input.Lines) > 50 {
		httpapi.WriteError(w, 400)
		return
	}
	lines := make([]httpapi.PurchaseBatchInputLine, 0, len(input.Lines))
	seen := map[int64]bool{}
	for _, raw := range input.Lines {
		f, valid := httpapi.DecodeObjectFields(bytes.NewReader(raw), 1024, "itemId", "quantity")
		item, iok := httpapi.ParseStrictInt64(f["itemId"], 1, 9007199254740991)
		qty, qok := httpapi.ParseStrictInt32(f["quantity"], 1, math.MaxInt32)
		if !valid || !iok || !qok || seen[item] {
			httpapi.WriteError(w, 400)
			return
		}
		seen[item] = true
		lines = append(lines, httpapi.PurchaseBatchInputLine{ItemId: item, Quantity: qty})
	}
	encoded, err := json.Marshal(lines)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	raw, err := a.queries.CreatePurchaseBatch(r.Context(), queries.CreatePurchaseBatchParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, RequestKey: pgtype.UUID{Bytes: request, Valid: true},
		Supplier: pgtype.UUID{Bytes: supplier, Valid: true}, Lines: encoded})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.PurchaseBatch
	if json.Unmarshal(raw, &out) != nil || !validPurchaseBatch(out, store) || out.RequestId != request || out.SupplierId != supplier || len(out.Lines) != len(lines) {
		httpapi.WriteError(w, 503)
		return
	}
	quantities := map[int64]int32{}
	for _, l := range lines {
		quantities[l.ItemId] = l.Quantity
	}
	for _, l := range out.Lines {
		if quantities[l.ItemId] != l.Quantity || l.Received != 0 {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Inventory) ListStorePurchaseBatches(w http.ResponseWriter, r *http.Request, store int64, params httpapi.ListStorePurchaseBatchesParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) {
		httpapi.WriteError(w, 400)
		return
	}
	var before pgtype.UUID
	if params.Before != nil {
		if *params.Before == uuid.Nil {
			httpapi.WriteError(w, 400)
			return
		}
		before = pgtype.UUID{Bytes: *params.Before, Valid: true}
	}
	raw, err := a.queries.PurchaseBatchPage(r.Context(), queries.PurchaseBatchPageParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, BeforeID: before})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out []httpapi.PurchaseBatch
	if json.Unmarshal(raw, &out) != nil || out == nil || len(out) > 50 {
		httpapi.WriteError(w, 503)
		return
	}
	seen := map[uuid.UUID]bool{}
	for _, b := range out {
		if !validPurchaseBatch(b, store) || seen[b.Id] || (params.Before != nil && b.Id == *params.Before) {
			httpapi.WriteError(w, 503)
			return
		}
		seen[b.Id] = true
	}
	httpapi.WriteJSON(w, 200, out)
}
