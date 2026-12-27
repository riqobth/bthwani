package finance

import (
	"net/http"

	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Finance) GetCaptainEarnings(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	receipt, err := a.queries.GetCaptainEarnings(r.Context(), payoutUUID(subject))
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) ListOperatorCaptainEarnings(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	receipt, err := a.queries.ListOperatorCaptainEarnings(r.Context(), payoutUUID(subject))
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) ListCaptainPayPolicies(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	receipt, err := a.queries.ListCaptainPayPolicies(r.Context(), payoutUUID(subject))
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) ApproveCaptainPayPolicy(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "currency", "amountMinor")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	request, rOK := fields["requestId"].(string)
	currency, cOK := fields["currency"].(string)
	id, idOK := httpapi.ParseCanonicalUUID(request)
	amount, amountOK := httpapi.ParseStrictInt64(fields["amountMinor"], 1, 9007199254740991)
	if !rOK || !cOK || !idOK || !amountOK || !httpapi.ValidCurrencyCodeSyntax(currency) {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.ApproveCaptainPayPolicy(r.Context(), financequeries.ApproveCaptainPayPolicyParams{
		Subject: payoutUUID(subject), RequestID: payoutUUID(id), Currency: currency, Amount: amount,
	})
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) ListLegacyCaptainPay(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	receipt, err := a.queries.ListLegacyCaptainPay(r.Context(), payoutUUID(subject))
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) ResolveLegacyCaptainPay(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "orderId", "assignmentRevision", "policyVersion", "reason")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	request, rOK := fields["requestId"].(string)
	reason, reasonOK := fields["reason"].(string)
	id, idOK := httpapi.ParseCanonicalUUID(request)
	order, orderOK := httpapi.ParseStrictInt64(fields["orderId"], 1, 9007199254740991)
	revision, revisionOK := httpapi.ParseStrictInt64(fields["assignmentRevision"], 1, 9007199254740991)
	policy, policyOK := httpapi.ParseStrictInt64(fields["policyVersion"], 1, 9007199254740991)
	if !rOK || !reasonOK || !idOK || !orderOK || !revisionOK || !policyOK || !validWalletReviewReason(reason) {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.ResolveLegacyCaptainPay(r.Context(), financequeries.ResolveLegacyCaptainPayParams{
		Subject: payoutUUID(subject), RequestID: payoutUUID(id), OrderID: order,
		AssignmentRevision: revision, PolicyVersion: policy, Reason: reason,
	})
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) GetCaptainEarning(w http.ResponseWriter, r *http.Request, orderID int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(orderID) {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.GetCaptainEarning(r.Context(), financequeries.GetCaptainEarningParams{
		Subject: payoutUUID(subject), OrderID: orderID,
	})
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) GetOperatorCaptainEarning(w http.ResponseWriter, r *http.Request, orderID int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(orderID) {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.GetOperatorCaptainEarning(r.Context(), financequeries.GetOperatorCaptainEarningParams{
		Subject: payoutUUID(subject), OrderID: orderID,
	})
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) GetOperatorLegacyCaptainPay(w http.ResponseWriter, r *http.Request, orderID int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(orderID) {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.GetOperatorLegacyCaptainPay(r.Context(), financequeries.GetOperatorLegacyCaptainPayParams{
		Subject: payoutUUID(subject), OrderID: orderID,
	})
	writePayoutReceipt(w, receipt, err)
}
