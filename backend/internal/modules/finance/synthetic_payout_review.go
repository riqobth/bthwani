package finance

import (
	"net/http"

	"github.com/google/uuid"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Finance) GetOperatorSyntheticPayout(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if requestID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.OperatorSyntheticPayout(r.Context(), financequeries.OperatorSyntheticPayoutParams{
		Subject: payoutUUID(subject), RequestID: payoutUUID(requestID),
	})
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) ListOperatorSyntheticPayouts(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	receipt, err := a.queries.ListSyntheticPayouts(r.Context(), payoutUUID(subject))
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) ReviewSyntheticPayout(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if requestID == uuid.Nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "decision", "reason")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	decision, dOK := fields["decision"].(string)
	reason, rOK := fields["reason"].(string)
	if !dOK || !rOK || (decision != "approve" && decision != "reject") || !validWalletReviewReason(reason) {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.ReviewSyntheticPayout(r.Context(), financequeries.ReviewSyntheticPayoutParams{
		Subject: payoutUUID(subject), RequestID: payoutUUID(requestID), Decision: map[string]string{"approve": "approved", "reject": "rejected"}[decision], Reason: reason,
	})
	writePayoutReceipt(w, receipt, err)
}
