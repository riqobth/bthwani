package commerce

import (
	"bytes"
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Commerce) GetStoreOrderAttention(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreOrderAttention(r.Context(), queries.StoreOrderAttentionParams{
		StoreID: id, ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true},
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	result, ok := parseStoreOrderAttention(raw, id)
	if !ok {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}

func parseStoreOrderAttention(raw []byte, storeID int64) (httpapi.StoreOrderAttention, bool) {
	var result httpapi.StoreOrderAttention
	var fields map[string]json.RawMessage
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	if json.Unmarshal(raw, &fields) != nil || len(fields) != 4 ||
		fields["asOf"] == nil || fields["items"] == nil || fields["more"] == nil || string(fields["more"]) == "null" || fields["storeId"] == nil ||
		decoder.Decode(&result) != nil || result.StoreId != storeID || result.AsOf.IsZero() ||
		result.Items == nil || len(result.Items) > 5 || (result.More && len(result.Items) != 5) {
		return result, false
	}
	priorities := map[httpapi.StoreOrderAttentionReason]int{
		httpapi.StoreOrderAttentionReasonAccept: 0, httpapi.StoreOrderAttentionReasonCustody: 1,
		httpapi.StoreOrderAttentionReasonReport: 2, httpapi.StoreOrderAttentionReasonInspect: 3,
		httpapi.StoreOrderAttentionReasonPrepare: 4, httpapi.StoreOrderAttentionReasonPickup: 5,
		httpapi.StoreOrderAttentionReasonDispatch: 6,
	}
	seen := make(map[int64]bool, len(result.Items))
	previousPriority, previousID := -1, int64(0)
	for _, item := range result.Items {
		priority, known := priorities[item.Reason]
		if !known || !httpapi.ValidSafeID(item.OrderId) || seen[item.OrderId] ||
			priority < previousPriority || (priority == previousPriority && item.OrderId <= previousID) {
			return result, false
		}
		seen[item.OrderId] = true
		previousPriority, previousID = priority, item.OrderId
	}
	return result, true
}
