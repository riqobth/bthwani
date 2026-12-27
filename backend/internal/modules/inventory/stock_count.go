package inventory

import (
	"encoding/json"
	"math"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// A missing reason is accepted only for replay of a historical receipt.
func countReason(fields map[string]any) (pgtype.Text, bool) {
	value, present := fields["reason"]
	if !present {
		return pgtype.Text{}, true
	}
	reason, ok := value.(string)
	if !ok || reason == "" || !httpapi.ValidTextField(reason, 240) {
		return pgtype.Text{}, false
	}
	return pgtype.Text{String: reason, Valid: true}, true
}

func validCountEvidence(reason pgtype.Text, returned, difference, approved *string, physical, before, held int32) bool {
	if !reason.Valid {
		return returned == nil && difference == nil && approved == nil
	}
	return returned != nil && *returned == reason.String && difference != nil &&
		*difference == strconv.FormatInt(int64(physical)-int64(before)-int64(held), 10) &&
		approved != nil && validCountMovementText(*approved)
}

func validCountMovementText(value string) bool {
	n, err := strconv.ParseInt(value, 10, 64)
	return err == nil && n > 0 && strconv.FormatInt(n, 10) == value
}

func (a Inventory) CountStoreItemStock(w http.ResponseWriter, r *http.Request, store, item int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 4096,
		[]string{"requestId", "stockId", "expectedMovement", "physicalQty"}, []string{"branchId", "reason"})
	reason, reasonOK := countReason(fields)
	request, requestOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	stock, stockOK := httpapi.ParseCanonicalUUID(fields["stockId"])
	physical, physicalOK := httpapi.ParseStrictInt32(fields["physicalQty"], 0, math.MaxInt32)
	movementText, _ := fields["expectedMovement"].(string)
	movement, err := strconv.ParseInt(movementText, 10, 64)
	if !ok || !reasonOK || !requestOK || !stockOK || !physicalOK || err != nil || movement < 1 || strconv.FormatInt(movement, 10) != movementText {
		httpapi.WriteError(w, 400)
		return
	}
	branchValue, branchPresent := fields["branchId"]
	branch, branchOK := httpapi.ParseCanonicalUUID(branchValue)
	if branchPresent && !branchOK {
		httpapi.WriteError(w, 400)
		return
	}
	var branchID pgtype.UUID
	if branchPresent {
		branchID = pgtype.UUID{Bytes: branch, Valid: true}
	}
	raw, err := a.queries.ApproveStockCount(r.Context(), queries.ApproveStockCountParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
		RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Stock: pgtype.UUID{Bytes: stock, Valid: true},
		Branch: branchID, Expected: movement, Physical: physical, Reason: reason,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var receipt httpapi.StockCountReceipt
	if json.Unmarshal(raw, &receipt) != nil || receipt.StoreId != store || receipt.ItemId != item ||
		receipt.RequestId != request || receipt.StockId != stock || receipt.ExpectedMovement != movementText ||
		receipt.PhysicalQty != physical || receipt.HeldQty < 0 ||
		!validCountEvidence(reason, receipt.Reason, receipt.DifferenceQty, receipt.ApprovedBy, physical, receipt.AvailableBefore, receipt.HeldQty) ||
		branchPresent != (receipt.BranchId != nil) || (branchPresent && *receipt.BranchId != branch) ||
		int64(receipt.AvailableAfter)+int64(receipt.HeldQty) != int64(physical) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, receipt)
}
