package finance

import (
	"io"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeOrderPay(body io.Reader) (httpapi.OrderPayInput, bool) {
	var out httpapi.OrderPayInput
	f, ok := httpapi.DecodeStringFields(body, 4096, "requestId")
	if !ok {
		return out, false
	}
	reqID, err := uuid.Parse(f["requestId"])
	if err != nil || reqID == uuid.Nil || len(f["requestId"]) != 36 {
		return out, false
	}
	return httpapi.OrderPayInput{RequestId: reqID}, true
}

func (a Finance) PayCustomerOrder(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, ok := decodeOrderPay(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	entryID, err := a.queries.HoldOrderPayment(r.Context(), financequeries.HoldOrderPaymentParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		TargetOrder: id,
		RequestKey:  pgtype.UUID{Bytes: input.RequestId, Valid: true},
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case entryID == 0:
		httpapi.WriteError(w, 404)
	case entryID < 0:
		httpapi.WriteError(w, 409)
	default:
		a.respondLedgerEntry(w, r, entryID)
	}
}

func (a Finance) RefundOrderHold(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	entryID, err := a.queries.ReleaseOrderHold(r.Context(), financequeries.ReleaseOrderHoldParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		TargetOrder: id,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case entryID == 0:
		httpapi.WriteError(w, 404)
	case entryID < 0:
		httpapi.WriteError(w, 409)
	default:
		a.respondLedgerEntry(w, r, entryID)
	}
}
