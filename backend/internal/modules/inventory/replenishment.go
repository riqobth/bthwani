package inventory

import (
	"encoding/json"
	"net/http"
	"regexp"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var replenishmentCount = regexp.MustCompile(`^(0|[1-9][0-9]{0,29})$`)

func (a Inventory) GetStoreItemReplenishmentEvidence(w http.ResponseWriter, r *http.Request, store, item int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReplenishmentEvidence(r.Context(), queries.ReplenishmentEvidenceParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
	})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.ReplenishmentEvidence
	if json.Unmarshal(raw, &out) != nil || out.StoreId != store || out.ItemId != item ||
		out.StockId.String() == "00000000-0000-0000-0000-000000000000" || out.Unit == "" ||
		out.HistoryDays < 0 || out.HistoryDays > 28 || !replenishmentCount.MatchString(out.Available) ||
		!replenishmentCount.MatchString(out.Consumed) || !replenishmentCount.MatchString(out.ConfirmedTransfers) || !replenishmentCount.MatchString(out.Incoming) ||
		!replenishmentCount.MatchString(out.UnitEpoch) || !replenishmentCount.MatchString(out.UnverifiedOrders) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
