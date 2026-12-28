package finance

import (
	"io"
	"net/http"

	"github.com/google/uuid"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Finance) RequestCaptainSyntheticPayout(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "provider", "currency", "amountMinor", "bindingVersion")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	request, rOK := fields["requestId"].(string)
	provider, pOK := fields["provider"].(string)
	currency, cOK := fields["currency"].(string)
	id, idOK := httpapi.ParseCanonicalUUID(request)
	amount, amountOK := httpapi.ParseStrictInt64(fields["amountMinor"], 1, 9007199254740991)
	version, versionOK := httpapi.ParseStrictInt64(fields["bindingVersion"], 0, 9007199254740991)
	if !rOK || !pOK || !cOK || !idOK || !amountOK || !versionOK || !httpapi.ValidCurrencyCodeSyntax(currency) ||
		(provider != "synthetic-a" && provider != "synthetic-b") {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.RequestCaptainSyntheticPayout(r.Context(), financequeries.RequestCaptainSyntheticPayoutParams{
		Subject: payoutUUID(subject), RequestID: payoutUUID(id), Provider: provider, Currency: currency, Amount: amount, BindingVersion: version,
	})
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) GetCaptainSyntheticPayout(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if requestID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.CaptainSyntheticPayout(r.Context(), financequeries.CaptainSyntheticPayoutParams{
		Subject: payoutUUID(subject), RequestID: payoutUUID(requestID),
	})
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) ListCaptainSyntheticPayouts(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	receipt, err := a.queries.CaptainSyntheticPayouts(r.Context(), payoutUUID(subject))
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) ListCaptainSyntheticPayoutDestinations(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	receipt, err := a.queries.CaptainSyntheticPayoutDestinations(r.Context(), payoutUUID(subject))
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) CancelCaptainSyntheticPayout(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	body, err := io.ReadAll(io.LimitReader(r.Body, 1))
	if requestID == uuid.Nil || err != nil || len(body) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.CancelCaptainSyntheticPayout(r.Context(), financequeries.CancelCaptainSyntheticPayoutParams{
		Subject: payoutUUID(subject), RequestID: payoutUUID(requestID),
	})
	if err != nil {
		writeWalletOwnershipError(w, err)
		return
	}
	httpapi.WriteJSON(w, 200, map[string]any{"requestId": requestID.String(), "cancelled": len(receipt) == 0 || string(receipt) == "null"})
}

func (a Finance) ListOperatorCaptainSyntheticPayouts(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	receipt, err := a.queries.ListCaptainSyntheticPayouts(r.Context(), payoutUUID(subject))
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) GetOperatorCaptainSyntheticPayout(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if requestID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.OperatorCaptainSyntheticPayout(r.Context(), financequeries.OperatorCaptainSyntheticPayoutParams{
		Subject: payoutUUID(subject), RequestID: payoutUUID(requestID),
	})
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) ReviewCaptainSyntheticPayout(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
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
	receipt, err := a.queries.ReviewCaptainSyntheticPayout(r.Context(), financequeries.ReviewCaptainSyntheticPayoutParams{
		Subject: payoutUUID(subject), RequestID: payoutUUID(requestID),
		Decision: map[string]string{"approve": "approved", "reject": "rejected"}[decision], Reason: reason,
	})
	writePayoutReceipt(w, receipt, err)
}
