package commerce

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validReviewReason(reason string) bool {
	switch reason {
	case "missing_item", "wrong_item", "damaged_item":
		return true
	default:
		return false
	}
}

func decodeAfterDeliveryProjection(raw []byte, orderID int64) (httpapi.AfterDeliveryReview, bool) {
	var out httpapi.AfterDeliveryReview
	ok := json.Unmarshal(raw, &out) == nil && out.OrderId == orderID && validReviewReason(string(out.Reason)) &&
		!out.SubmittedAt.IsZero() && (out.AcknowledgedAt == nil || !out.AcknowledgedAt.Before(out.SubmittedAt))
	return out, ok
}

func writeAfterDeliveryResult(w http.ResponseWriter, raw []byte, err error, orderID int64, ack bool) {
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
	review, ok := decodeAfterDeliveryProjection(raw, orderID)
	if !ok || ack && review.AcknowledgedAt == nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, review)
}

func (a Commerce) ReportAfterDeliveryReview(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStringFields(r.Body, 1024, "reason")
	if !ok || !validReviewReason(fields["reason"]) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.RequestAfterDeliveryReview(r.Context(), commercequeries.RequestAfterDeliveryReviewParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Reason: fields["reason"],
	})
	writeAfterDeliveryResult(w, raw, err, id, false)
}

func (a Commerce) AcknowledgeAfterDeliveryReview(w http.ResponseWriter, r *http.Request, id, orderId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(orderId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStringFields(r.Body, 1024, "action")
	if !ok || fields["action"] != "acknowledge" {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.AckAfterDeliveryReview(r.Context(), commercequeries.AckAfterDeliveryReviewParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, TargetOrder: orderId,
	})
	writeAfterDeliveryResult(w, raw, err, orderId, true)
}
