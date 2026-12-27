package inventory

import (
	"encoding/json"
	"math"
	"net/http"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func lotDate(s string) (time.Time, bool) {
	d, err := time.Parse("2006-01-02", s)
	return d, err == nil && s >= "1900-01-01" && s <= "2090-12-31"
}
func validPurchaseLot(l httpapi.PurchaseLot, item int64) bool {
	if l.RequestId == uuid.Nil || l.OrderId == uuid.Nil || l.StockId == uuid.Nil || l.ItemId != item || l.Quantity < 1 ||
		l.LotCode == "" || strings.TrimSpace(l.LotCode) != l.LotCode || !httpapi.ValidTextField(l.LotCode, 80) ||
		l.Reference == "" || !httpapi.ValidTextField(l.Reference, 120) || l.RecordedAt.IsZero() || (l.BranchId != nil && *l.BranchId == uuid.Nil) {
		return false
	}
	if l.ExpiresOn != nil {
		_, ok := lotDate(*l.ExpiresOn)
		return ok
	}
	return true
}
func (a Inventory) ReceiveStoreItemPurchaseLot(w http.ResponseWriter, r *http.Request, store, item int64, order uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || order == uuid.Nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 4096, []string{"requestId", "stockId", "quantity", "reference", "lotCode"}, []string{"branchId", "expiresOn"})
	request, rok := httpapi.ParseCanonicalUUID(f["requestId"])
	stock, sok := httpapi.ParseCanonicalUUID(f["stockId"])
	qty, qok := httpapi.ParseStrictInt32(f["quantity"], 1, math.MaxInt32)
	reference, refOK := f["reference"].(string)
	code, cok := f["lotCode"].(string)
	if !ok || !rok || !sok || !qok || !refOK || !cok || reference == "" || code == "" || strings.TrimSpace(reference) != reference ||
		strings.TrimSpace(code) != code || !httpapi.ValidTextField(reference, 120) || !httpapi.ValidTextField(code, 80) {
		httpapi.WriteError(w, 400)
		return
	}
	p := queries.ReceivePurchaseLotParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
		OrderKey: pgtype.UUID{Bytes: order, Valid: true}, RequestKey: pgtype.UUID{Bytes: request, Valid: true},
		Stock: pgtype.UUID{Bytes: stock, Valid: true}, Units: qty, Reference: reference, LotCode: code}
	var branch uuid.UUID
	if value, present := f["branchId"]; present {
		var valid bool
		branch, valid = httpapi.ParseCanonicalUUID(value)
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		p.Branch = pgtype.UUID{Bytes: branch, Valid: true}
	}
	var expiry *string
	if value, present := f["expiresOn"]; present {
		s, ok := value.(string)
		d, valid := lotDate(s)
		if !ok || !valid {
			httpapi.WriteError(w, 400)
			return
		}
		expiry = &s
		p.ExpiresOn = pgtype.Date{Time: d, Valid: true}
	}
	raw, err := a.queries.ReceivePurchaseLot(r.Context(), p)
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.PurchaseLotReceipt
	if json.Unmarshal(raw, &out) != nil || !validPurchaseLot(out.Lot, item) || out.Lot.RequestId != request || out.Lot.OrderId != order ||
		out.Lot.StockId != stock || out.Lot.Quantity != qty || out.Lot.Reference != reference || out.Lot.LotCode != code ||
		(out.Lot.ExpiresOn == nil) != (expiry == nil) || (expiry != nil && *out.Lot.ExpiresOn != *expiry) ||
		(out.Lot.BranchId == nil) != (branch == uuid.Nil) || (out.Lot.BranchId != nil && *out.Lot.BranchId != branch) ||
		out.Receipt.RequestId != request || out.Receipt.StoreId != store || out.Receipt.ItemId != item || out.Receipt.StockId != stock ||
		(out.Receipt.BranchId == nil) != (branch == uuid.Nil) ||
		(out.Receipt.LocationStockId == nil) != (branch == uuid.Nil) ||
		(out.Receipt.BranchId != nil && *out.Receipt.BranchId != branch) ||
		(out.Receipt.LocationStockId != nil && *out.Receipt.LocationStockId == stock) ||
		out.Receipt.Unit == "" || out.Receipt.Quantity != qty || out.Receipt.Reference != reference || out.Receipt.AvailableBefore < 0 ||
		int64(out.Receipt.AvailableAfter) != int64(out.Receipt.AvailableBefore)+int64(qty) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
func (a Inventory) ListStoreItemPurchaseLots(w http.ResponseWriter, r *http.Request, store, item int64, params httpapi.ListStoreItemPurchaseLotsParams) {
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
	raw, err := a.queries.PurchaseLotPage(r.Context(), queries.PurchaseLotPageParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item, BeforeID: before})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var rows []httpapi.PurchaseLot
	if json.Unmarshal(raw, &rows) != nil || rows == nil || len(rows) > 100 {
		httpapi.WriteError(w, 503)
		return
	}
	seen := map[uuid.UUID]bool{}
	for _, l := range rows {
		if !validPurchaseLot(l, item) || seen[l.RequestId] || (params.Before != nil && l.RequestId == *params.Before) {
			httpapi.WriteError(w, 503)
			return
		}
		seen[l.RequestId] = true
	}
	httpapi.WriteJSON(w, 200, rows)
}

func (a Inventory) SearchStorePurchaseLots(w http.ResponseWriter, r *http.Request, store int64, params httpapi.SearchStorePurchaseLotsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	code := params.LotCode
	if !httpapi.ValidSafeID(store) || code == "" || strings.TrimSpace(code) != code || !httpapi.ValidTextField(code, 80) {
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
	raw, err := a.queries.PurchaseLotSearch(r.Context(), queries.PurchaseLotSearchParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, Code: code, BeforeID: before,
	})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var rows []httpapi.PurchaseLot
	if json.Unmarshal(raw, &rows) != nil || rows == nil || len(rows) > 100 {
		httpapi.WriteError(w, 503)
		return
	}
	seen := map[uuid.UUID]bool{}
	for _, row := range rows {
		if !httpapi.ValidSafeID(row.ItemId) || !validPurchaseLot(row, row.ItemId) || row.LotCode != code ||
			seen[row.RequestId] || (params.Before != nil && row.RequestId == *params.Before) {
			httpapi.WriteError(w, 503)
			return
		}
		seen[row.RequestId] = true
	}
	httpapi.WriteJSON(w, 200, rows)
}
