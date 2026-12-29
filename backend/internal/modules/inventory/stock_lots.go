package inventory

import (
	"encoding/json"
	"net/http"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Inventory) ListStoreItemStockLotBalances(w http.ResponseWriter, r *http.Request, store, item int64, params httpapi.ListStoreItemStockLotBalancesParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) {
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
	raw, err := a.queries.OwnerStockLotPage(r.Context(), queries.OwnerStockLotPageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item, BeforeID: before})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var rows []httpapi.StockLotBalance
	if json.Unmarshal(raw, &rows) != nil || rows == nil || len(rows) > 100 {
		httpapi.WriteError(w, 503)
		return
	}
	seen := map[uuid.UUID]bool{}
	for _, v := range rows {
		if v.Id == uuid.Nil || v.LotId == uuid.Nil || v.StockId == uuid.Nil || v.Quantity < 0 || v.Code == "" ||
			strings.TrimSpace(v.Code) != v.Code || !httpapi.ValidTextField(v.Code, 80) || v.Unit == "" ||
			!httpapi.ValidTextField(v.Unit, 40) || seen[v.Id] || (params.Before != nil && v.Id == *params.Before) {
			httpapi.WriteError(w, 503)
			return
		}
		if v.ExpiresOn != nil {
			if _, ok := lotDate(*v.ExpiresOn); !ok {
				httpapi.WriteError(w, 503)
				return
			}
		}
		if v.BranchId != nil && *v.BranchId == uuid.Nil {
			httpapi.WriteError(w, 503)
			return
		}
		seen[v.Id] = true
	}
	httpapi.WriteJSON(w, 200, rows)
}

func (a Inventory) StopStoreItemUnsafeLot(w http.ResponseWriter, r *http.Request, store, item int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 4096, []string{"requestId", "lotId", "reason"}, nil)
	request, rok := httpapi.ParseCanonicalUUID(f["requestId"])
	lot, lok := httpapi.ParseCanonicalUUID(f["lotId"])
	reason, why := f["reason"].(string)
	if !ok || !rok || !lok || !why || reason == "" || strings.TrimSpace(reason) != reason || !httpapi.ValidTextField(reason, 240) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StopUnsafeLot(r.Context(), queries.StopUnsafeLotParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
		RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Lot: pgtype.UUID{Bytes: lot, Valid: true}, Reason: reason,
	})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.UnsafeLotStopReceipt
	if json.Unmarshal(raw, &out) != nil || out.RequestId != request || out.StoreId != store ||
		out.ItemId != item || out.LotId != lot || out.Reason != reason {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Inventory) AdjustStoreItemStockLot(w http.ResponseWriter, r *http.Request, store, item int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 4096, []string{"requestId", "stockId", "lotId", "expectedQuantity", "quantity", "reason"}, nil)
	request, rok := httpapi.ParseCanonicalUUID(f["requestId"])
	stock, sok := httpapi.ParseCanonicalUUID(f["stockId"])
	lot, lok := httpapi.ParseCanonicalUUID(f["lotId"])
	expected, eok := httpapi.ParseStrictInt32(f["expectedQuantity"], 1, 2147483647)
	units, uok := httpapi.ParseStrictInt32(f["quantity"], 1, 2147483647)
	reason, why := f["reason"].(string)
	if !ok || !rok || !sok || !lok || !eok || !uok || units > expected || !why ||
		(reason != "expired" && reason != "damaged" && reason != "count_difference") {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.AdjustStockLot(r.Context(), queries.AdjustStockLotParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
		RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Stock: pgtype.UUID{Bytes: stock, Valid: true}, Lot: pgtype.UUID{Bytes: lot, Valid: true},
		Expected: expected, Units: units, Reason: reason})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.StockLotAdjustmentReceipt
	if json.Unmarshal(raw, &out) != nil || out.RequestId != request || out.StoreId != store || out.ItemId != item ||
		out.StockId != stock || out.LotId != lot || out.Quantity != units || out.Remaining != expected-units || string(out.Reason) != reason {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
