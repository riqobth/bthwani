package finance

import (
	"net/http"

	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Finance) GetOperatorPartialInspectedWalletRefund(w http.ResponseWriter, r *http.Request, orderID, itemID int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(orderID) || !httpapi.ValidSafeID(itemID) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadPartialInspectedWalletRefund(r.Context(), financequeries.ReadPartialInspectedWalletRefundParams{
		Subject: payoutUUID(subject), TargetOrder: orderID, TargetItem: itemID,
	})
	writeInspectedRefund(w, raw, err, inspectedRefundScope{orderID: orderID, itemID: itemID, partial: true})
}
func (a Finance) RecordPartialInspectedWalletRefund(w http.ResponseWriter, r *http.Request, orderID, itemID int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(orderID) || !httpapi.ValidSafeID(itemID) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStringFields(r.Body, 2048, "requestId", "version", "reason")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	request, idOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	if !idOK || !inspectedRefundVersion.MatchString(fields["version"]) || fields["reason"] != "partial_return_verified" {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.RefundPartialInspectedWalletOrder(r.Context(), financequeries.RefundPartialInspectedWalletOrderParams{
		Subject: payoutUUID(subject), TargetOrder: orderID, TargetItem: itemID, RequestKey: payoutUUID(request),
		ExpectedVersion: fields["version"], Reason: fields["reason"],
	})
	writeInspectedRefund(w, raw, err, inspectedRefundScope{
		orderID: orderID, itemID: itemID, partial: true, requestID: request, version: fields["version"], reason: fields["reason"],
	})
}
func (a Finance) GetCustomerPartialInspectedWalletRefund(w http.ResponseWriter, r *http.Request, orderID, itemID int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(orderID) || !httpapi.ValidSafeID(itemID) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CustomerPartialInspectedWalletRefund(r.Context(), financequeries.CustomerPartialInspectedWalletRefundParams{
		Subject: payoutUUID(subject), TargetOrder: orderID, TargetItem: itemID,
	})
	writeInspectedRefund(w, raw, err, inspectedRefundScope{orderID: orderID, itemID: itemID, partial: true, readback: true})
}
func (a Finance) GetMerchantPartialInspectedWalletRefund(w http.ResponseWriter, r *http.Request, orderID, itemID int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(orderID) || !httpapi.ValidSafeID(itemID) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.MerchantPartialInspectedWalletRefund(r.Context(), financequeries.MerchantPartialInspectedWalletRefundParams{
		Subject: payoutUUID(subject), TargetOrder: orderID, TargetItem: itemID,
	})
	writeInspectedRefund(w, raw, err, inspectedRefundScope{orderID: orderID, itemID: itemID, partial: true, readback: true})
}
