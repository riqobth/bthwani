package inventory

import (
	"encoding/json"
	"math"
	"net/http"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Inventory) GetStoreItemStockLocations(w http.ResponseWriter, r *http.Request, id, itemId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(itemId) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetOwnerStockLocations(r.Context(), catalogqueries.GetOwnerStockLocationsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, TargetOffer: itemId,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var out httpapi.StockLocationBalances
	if json.Unmarshal(raw, &out) != nil || out.StoreId != id || out.ItemId != itemId || out.StockId == uuid.Nil || out.Branches == nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}

func stockUUID(value any) (uuid.UUID, bool) {
	s, ok := value.(string)
	if !ok {
		return uuid.Nil, false
	}
	id, err := uuid.Parse(s)
	return id, err == nil && id != uuid.Nil && id.String() == s
}

func (a Inventory) TransferStoreItemStock(w http.ResponseWriter, r *http.Request, id, itemId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(itemId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "branchId", "direction", "quantity", "revision")
	request, requestOK := stockUUID(fields["requestId"])
	branch, branchOK := stockUUID(fields["branchId"])
	quantity, qtyOK := httpapi.ParseStrictInt32(fields["quantity"], 1, math.MaxInt32)
	flow, flowOK := fields["direction"].(string)
	revisionStr, _ := fields["revision"].(string)
	revision, revErr := strconv.ParseInt(revisionStr, 10, 64)
	if !ok || !requestOK || !branchOK || !qtyOK || !flowOK || (flow != "to_branch" && flow != "from_branch") ||
		revErr != nil || revision < 1 || strconv.FormatInt(revision, 10) != revisionStr {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.TransferOwnerBranchStock(r.Context(), catalogqueries.TransferOwnerBranchStockParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, TargetOffer: itemId,
		RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Branch: pgtype.UUID{Bytes: branch, Valid: true}, Flow: flow, Units: quantity, Expected: revision,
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
	var out httpapi.StockTransferReceipt
	if json.Unmarshal(raw, &out) != nil || out.StoreId != id || out.ItemId != itemId || out.StockId == uuid.Nil ||
		out.BranchId != branch || out.RequestId != request || string(out.Direction) != flow || out.Quantity != quantity {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
