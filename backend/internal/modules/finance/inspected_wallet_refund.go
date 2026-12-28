package finance

import (
	"encoding/json"
	"net/http"
	"regexp"

	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var inspectedRefundVersion = regexp.MustCompile("^[a-f0-9]{64}$")

func writeInspectedRefund(w http.ResponseWriter, raw []byte, err error, scope inspectedRefundScope) {
	if err != nil {
		writeWalletOwnershipError(w, err)
		return
	}
	code := string(raw)
	switch code {
	case "", "null":
		httpapi.WriteError(w, 404)
		return
	case "400", `"400"`:
		httpapi.WriteError(w, 400)
		return
	case "403", `"403"`:
		httpapi.WriteError(w, 403)
		return
	case "404", `"404"`:
		httpapi.WriteError(w, 404)
		return
	case "409", `"409"`:
		httpapi.WriteError(w, 409)
		return
	}
	if !scope.valid(raw) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func (a Finance) GetOperatorInspectedWalletRefund(w http.ResponseWriter, r *http.Request, orderID, itemID int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(orderID) || !httpapi.ValidSafeID(itemID) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadInspectedWalletRefund(r.Context(), financequeries.ReadInspectedWalletRefundParams{
		Subject: payoutUUID(subject), TargetOrder: orderID, TargetItem: itemID,
	})
	writeInspectedRefund(w, raw, err, inspectedRefundScope{orderID: orderID, itemID: itemID})
}
func (a Finance) RecordInspectedWalletRefund(w http.ResponseWriter, r *http.Request, orderID, itemID int64) {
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
	if !idOK || !inspectedRefundVersion.MatchString(fields["version"]) || fields["reason"] != "full_return_verified" {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.RefundInspectedWalletOrder(r.Context(), financequeries.RefundInspectedWalletOrderParams{
		Subject: payoutUUID(subject), TargetOrder: orderID, TargetItem: itemID, RequestKey: payoutUUID(request),
		ExpectedVersion: fields["version"], Reason: fields["reason"],
	})
	writeInspectedRefund(w, raw, err, inspectedRefundScope{
		orderID: orderID, itemID: itemID, requestID: request, version: fields["version"], reason: fields["reason"],
	})
}
func (a Finance) GetCustomerInspectedWalletRefund(w http.ResponseWriter, r *http.Request, orderID, itemID int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(orderID) || !httpapi.ValidSafeID(itemID) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CustomerInspectedWalletRefund(r.Context(), financequeries.CustomerInspectedWalletRefundParams{
		Subject: payoutUUID(subject), TargetOrder: orderID, TargetItem: itemID,
	})
	writeInspectedRefund(w, raw, err, inspectedRefundScope{orderID: orderID, itemID: itemID, readback: true})
}
func (a Finance) GetMerchantInspectedWalletRefund(w http.ResponseWriter, r *http.Request, orderID, itemID int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(orderID) || !httpapi.ValidSafeID(itemID) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.MerchantInspectedWalletRefund(r.Context(), financequeries.MerchantInspectedWalletRefundParams{
		Subject: payoutUUID(subject), TargetOrder: orderID, TargetItem: itemID,
	})
	writeInspectedRefund(w, raw, err, inspectedRefundScope{orderID: orderID, itemID: itemID, readback: true})
}
