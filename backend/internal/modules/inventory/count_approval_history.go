package inventory

import (
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Inventory) GetStoreItemCountApprovalHistory(w http.ResponseWriter, r *http.Request, store, item int64, stock uuid.UUID, params httpapi.GetStoreItemCountApprovalHistoryParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || stock == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	var before pgtype.Int8
	if params.Before != nil {
		n, valid := validCountMovement(*params.Before)
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		before = pgtype.Int8{Int64: n, Valid: true}
	}
	raw, err := a.queries.OwnerCountApprovalHistory(r.Context(), queries.OwnerCountApprovalHistoryParams{
		Subject: bundleUUID(subject), TargetStore: store, TargetOffer: item, Stock: bundleUUID(stock), BeforeBasis: before,
	})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.CountApprovalHistory
	if json.Unmarshal(raw, &out) != nil || out.StoreId != store || out.ItemId != item || out.StockId != stock || out.Entries == nil || len(out.Entries) > 20 {
		httpapi.WriteError(w, 503)
		return
	}
	var previous int64
	if before.Valid {
		previous = before.Int64
	}
	for _, entry := range out.Entries {
		basis, valid := validCountMovement(entry.ExpectedMovement)
		expected, err := strconv.ParseInt(entry.ExpectedQty, 10, 64)
		if !valid || (previous > 0 && basis >= previous) || err != nil || expected < 0 || expected > 4294967294 || strconv.FormatInt(expected, 10) != entry.ExpectedQty ||
			entry.RequestId == uuid.Nil || entry.PhysicalQty < 0 || entry.Reason == "" || !httpapi.ValidTextField(entry.Reason, 240) ||
			!validCountMovementText(entry.ApprovedBy) || entry.Unit == "" || !httpapi.ValidTextField(entry.Unit, 40) || entry.RecordedAt.IsZero() ||
			(!entry.LotCount && entry.LotId != nil) || (entry.LotId != nil && *entry.LotId == uuid.Nil) ||
			(entry.LotId == nil) != (entry.LotCode == nil) || (entry.LotCode != nil && (*entry.LotCode == "" || !httpapi.ValidTextField(*entry.LotCode, 80))) ||
			entry.DifferenceQty != strconv.FormatInt(int64(entry.PhysicalQty)-expected, 10) {
			httpapi.WriteError(w, 503)
			return
		}
		previous = basis
	}
	if out.Next != nil && (len(out.Entries) != 20 || *out.Next != strconv.FormatInt(previous, 10)) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
