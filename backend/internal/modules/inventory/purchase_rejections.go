package inventory

import (
	"encoding/json"
	"math"
	"net/http"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Inventory) RejectStoreItemPurchaseDelivery(w http.ResponseWriter, r *http.Request, store, item int64, order uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || order == uuid.Nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 4096, []string{"requestId", "stockId", "quantity", "reference", "reason"}, nil)
	request, requestOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	stock, stockOK := httpapi.ParseCanonicalUUID(fields["stockId"])
	quantity, quantityOK := httpapi.ParseStrictInt32(fields["quantity"], 1, math.MaxInt32)
	reference, referenceOK := fields["reference"].(string)
	reason, reasonOK := fields["reason"].(string)
	if !ok || !requestOK || !stockOK || !quantityOK || !referenceOK || !reasonOK || reference == "" || reason == "" ||
		!httpapi.ValidTextField(reference, 120) || !httpapi.ValidTextField(reason, 240) ||
		strings.TrimSpace(reference) != reference || strings.TrimSpace(reason) != reason {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.RejectPurchaseDelivery(r.Context(), queries.RejectPurchaseDeliveryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
		OrderKey: pgtype.UUID{Bytes: order, Valid: true}, RequestKey: pgtype.UUID{Bytes: request, Valid: true},
		TargetStock: pgtype.UUID{Bytes: stock, Valid: true}, Units: quantity, Reference: reference, Reason: reason,
	})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.PurchaseDeliveryRejection
	if json.Unmarshal(raw, &out) != nil || out.RequestId != request || out.OrderId != order || out.StockId != stock ||
		out.Quantity != quantity || out.Reference != reference || out.Reason != reason || out.RecordedAt.IsZero() {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Inventory) ListStoreItemPurchaseDeliveryRejections(w http.ResponseWriter, r *http.Request, store, item int64, order uuid.UUID, params httpapi.ListStoreItemPurchaseDeliveryRejectionsParams) {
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
	raw, err := a.queries.PurchaseRejectionPage(r.Context(), queries.PurchaseRejectionPageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
		OrderKey: pgtype.UUID{Bytes: order, Valid: true}, BeforeKey: before,
	})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out []httpapi.PurchaseDeliveryRejection
	if json.Unmarshal(raw, &out) != nil || out == nil || len(out) > 100 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, row := range out {
		if row.OrderId != order || row.RequestId == uuid.Nil || row.StockId == uuid.Nil || row.Quantity < 1 ||
			row.Reference == "" || row.Reason == "" || row.RecordedAt.IsZero() {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, out)
}
