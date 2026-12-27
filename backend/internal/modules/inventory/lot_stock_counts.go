package inventory

import (
	"encoding/json"
	"math"
	"net/http"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validCountMovement(text string) (int64, bool) {
	n, err := strconv.ParseInt(text, 10, 64)
	return n, err == nil && n > 0 && strconv.FormatInt(n, 10) == text
}
func validCountHeld(text string) bool {
	n, err := strconv.ParseUint(text, 10, 64)
	return err == nil && strconv.FormatUint(n, 10) == text
}
func (a Inventory) GetStoreItemStockLotCountPage(w http.ResponseWriter, r *http.Request, store, item int64, stock uuid.UUID, params httpapi.GetStoreItemStockLotCountPageParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || stock == uuid.Nil || (params.After != nil && *params.After == uuid.Nil) {
		httpapi.WriteError(w, 400)
		return
	}
	var after pgtype.UUID
	if params.After != nil {
		after = bundleUUID(*params.After)
	}
	raw, err := a.queries.OwnerLotCountPage(r.Context(), queries.OwnerLotCountPageParams{
		Subject: bundleUUID(subject), TargetStore: store, TargetOffer: item, Stock: bundleUUID(stock), AfterID: after})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.StockLotCountPage
	if json.Unmarshal(raw, &out) != nil || out.StockId != stock || out.Lots == nil || len(out.Lots) > 100 ||
		out.Unit == "" || out.Untracked.Available < 0 || !validCountHeld(out.Untracked.Held) {
		httpapi.WriteError(w, 503)
		return
	}
	if _, ok := validCountMovement(out.ExpectedMovement); !ok {
		httpapi.WriteError(w, 503)
		return
	}
	previous := uuid.Nil.String()
	if params.After != nil {
		previous = params.After.String()
	}
	for _, lot := range out.Lots {
		if lot.LotId == uuid.Nil || lot.LotId.String() <= previous || lot.Code == "" || lot.Unit != out.Unit || lot.Available < 0 || !validCountHeld(lot.Held) {
			httpapi.WriteError(w, 503)
			return
		}
		previous = lot.LotId.String()
	}
	if out.Next != nil && (len(out.Lots) != 100 || out.Next.String() != previous) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Inventory) CountStoreItemStockLot(w http.ResponseWriter, r *http.Request, store, item int64, stock uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || stock == uuid.Nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptionalNullable(r.Body, 4096, []string{"requestId", "expectedMovement", "lotId", "physicalQty"}, []string{"reason"}, []string{"lotId"})
	reason, reasonOK := countReason(fields)
	request, requestOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	physical, physicalOK := httpapi.ParseStrictInt32(fields["physicalQty"], 0, math.MaxInt32)
	movementText, _ := fields["expectedMovement"].(string)
	movement, movementOK := validCountMovement(movementText)
	var lot pgtype.UUID
	if fields["lotId"] != nil {
		id, valid := httpapi.ParseCanonicalUUID(fields["lotId"])
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		lot = bundleUUID(id)
	}
	if !ok || !reasonOK || !requestOK || !physicalOK || !movementOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ApproveStockCount(r.Context(), queries.ApproveStockCountParams{
		Subject: bundleUUID(subject), TargetStore: store, TargetOffer: item, RequestKey: bundleUUID(request),
		Stock: bundleUUID(stock), Lot: lot, LotCount: true, Expected: movement, Physical: physical, Reason: reason,
	})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.StockLotCountReceipt
	if json.Unmarshal(raw, &out) != nil || out.RequestId != request || out.StockId != stock || out.StoreId != store || out.ItemId != item ||
		out.ExpectedMovement != movementText || out.PhysicalQty != physical || out.Unit == "" || out.Held < 0 || out.AvailableBefore < 0 ||
		!validCountEvidence(reason, out.Reason, out.DifferenceQty, out.ApprovedBy, physical, out.AvailableBefore, out.Held) ||
		int64(out.AvailableAfter)+int64(out.Held) != int64(physical) || (out.LotId != nil) != lot.Valid ||
		(lot.Valid && *out.LotId != lot.Bytes) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
