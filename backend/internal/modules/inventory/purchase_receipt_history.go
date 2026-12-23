package inventory

import (
	"encoding/json"
	"net/http"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Inventory) ListStoreItemPurchaseReceipts(w http.ResponseWriter, r *http.Request, store, item int64, order uuid.UUID, params httpapi.ListStoreItemPurchaseReceiptsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || order == uuid.Nil {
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
	raw, err := a.queries.PurchaseReceiptPage(r.Context(), queries.PurchaseReceiptPageParams{
		Subject: bundleUUID(subject), TargetStore: store, TargetOffer: item, OrderKey: bundleUUID(order), BeforeKey: before,
	})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var rows []httpapi.PurchaseReceiptHistoryEntry
	if json.Unmarshal(raw, &rows) != nil || rows == nil || len(rows) > 100 {
		httpapi.WriteError(w, 503)
		return
	}
	seen := make(map[uuid.UUID]bool, len(rows))
	for _, row := range rows {
		if row.OrderId != order || row.StoreId != store || row.ItemId != item || row.RequestId == uuid.Nil || row.StockId == uuid.Nil ||
			seen[row.RequestId] || (params.Before != nil && row.RequestId == *params.Before) || row.Quantity < 1 ||
			row.Reference == "" || !httpapi.ValidTextField(row.Reference, 120) || strings.TrimSpace(row.Reference) != row.Reference ||
			row.Unit == "" || !httpapi.ValidTextField(row.Unit, 40) || row.RecordedAt.IsZero() ||
			(row.BranchId != nil && *row.BranchId == uuid.Nil) ||
			(row.BranchId == nil) != (row.BranchName == nil) ||
			(row.BranchName != nil && (*row.BranchName == "" || !httpapi.ValidTextField(*row.BranchName, 100))) ||
			(row.LotCode != nil && (*row.LotCode == "" || !httpapi.ValidTextField(*row.LotCode, 80))) ||
			(row.ExpiresOn != nil && (row.LotCode == nil || row.ExpiresOn.Time.IsZero())) {
			httpapi.WriteError(w, 503)
			return
		}
		seen[row.RequestId] = true
	}
	httpapi.WriteJSON(w, 200, rows)
}
