package inventory

import (
	"encoding/json"
	"math"
	"net/http"
	"strings"

	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Inventory) ReceiveStoreItemStock(w http.ResponseWriter, r *http.Request, store, item int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 4096,
		[]string{"requestId", "stockId", "quantity", "reference"}, []string{"branchId"})
	request, requestOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	stock, stockOK := httpapi.ParseCanonicalUUID(fields["stockId"])
	quantity, qtyOK := httpapi.ParseStrictInt32(fields["quantity"], 1, math.MaxInt32)
	reference, refOK := fields["reference"].(string)
	if !ok || !requestOK || !stockOK || !qtyOK || !refOK || reference == "" || !httpapi.ValidTextField(reference, 120) || strings.TrimSpace(reference) != reference {
		httpapi.WriteError(w, 400)
		return
	}
	branchValue, branchPresent := fields["branchId"]
	branch, branchOK := httpapi.ParseCanonicalUUID(branchValue)
	var raw []byte
	var err error
	if branchPresent {
		if !branchOK {
			httpapi.WriteError(w, 400)
			return
		}
		raw, err = a.queries.ReceiveBranchStock(r.Context(), queries.ReceiveBranchStockParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
			RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Stock: pgtype.UUID{Bytes: stock, Valid: true},
			Branch: pgtype.UUID{Bytes: branch, Valid: true}, Units: quantity, Reference: reference,
		})
	} else {
		raw, err = a.queries.ReceiveStock(r.Context(), queries.ReceiveStockParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
			RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Stock: pgtype.UUID{Bytes: stock, Valid: true}, Units: quantity, Reference: reference,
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
	var receipt httpapi.StockReceipt
	if json.Unmarshal(raw, &receipt) != nil || receipt.RequestId != request || receipt.StockId != stock ||
		receipt.StoreId != store || receipt.ItemId != item || receipt.Quantity != quantity || receipt.Reference != reference ||
		branchPresent != (receipt.BranchId != nil) || branchPresent != (receipt.LocationStockId != nil) ||
		(branchPresent && (*receipt.BranchId != branch || *receipt.LocationStockId == stock)) ||
		receipt.AvailableBefore < 0 || int64(receipt.AvailableAfter) != int64(receipt.AvailableBefore)+int64(quantity) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, receipt)
}
