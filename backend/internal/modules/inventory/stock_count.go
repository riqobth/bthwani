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
		[]string{"requestId", "stockId", "expectedMovement", "physicalQty"}, []string{"branchId"})
	request, requestOK := stockUUID(fields["requestId"])
	stock, stockOK := stockUUID(fields["stockId"])
	physical, physicalOK := httpapi.ParseStrictInt32(fields["physicalQty"], 0, math.MaxInt32)
	movementText, _ := fields["expectedMovement"].(string)
	movement, err := strconv.ParseInt(movementText, 10, 64)
	if !ok || !requestOK || !stockOK || !physicalOK || err != nil || movement < 1 || strconv.FormatInt(movement, 10) != movementText {
		httpapi.WriteError(w, 400)
		return
	}
	var raw []byte
	branchValue, branchPresent := fields["branchId"]
	branch, branchOK := stockUUID(branchValue)
	if branchPresent {
		if !branchOK {
			httpapi.WriteError(w, 400)
			return
		}
		raw, err = a.queries.CountBranchStock(r.Context(), queries.CountBranchStockParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
			RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Stock: pgtype.UUID{Bytes: stock, Valid: true},
			Branch: pgtype.UUID{Bytes: branch, Valid: true}, ExpectedMovement: movement, Physical: physical,
		})
	} else {
		raw, err = a.queries.CountCentralStock(r.Context(), queries.CountCentralStockParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
			RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Stock: pgtype.UUID{Bytes: stock, Valid: true},
			ExpectedMovement: movement, Physical: physical,
		})
	}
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
		branchPresent != (receipt.BranchId != nil) || (branchPresent && *receipt.BranchId != branch) ||
		int64(receipt.AvailableAfter)+int64(receipt.HeldQty) != int64(physical) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, receipt)
}
