package finance

import (
	"io"
	"net/http"

	"github.com/google/uuid"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Finance) RequestMerchantSyntheticPayout(w http.ResponseWriter, r *http.Request) {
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
	receipt, err := a.queries.RequestMerchantSyntheticPayout(r.Context(), financequeries.RequestMerchantSyntheticPayoutParams{
		Subject: payoutUUID(subject), RequestID: payoutUUID(id), Provider: provider, Currency: currency, Amount: amount, BindingVersion: version,
	})
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) GetMerchantSyntheticPayout(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if requestID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.MerchantSyntheticPayout(r.Context(), financequeries.MerchantSyntheticPayoutParams{
		Subject: payoutUUID(subject), RequestID: payoutUUID(requestID),
	})
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) ListMerchantSyntheticPayouts(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	receipt, err := a.queries.MerchantSyntheticPayouts(r.Context(), payoutUUID(subject))
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) ListMerchantSyntheticPayoutDestinations(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	receipt, err := a.queries.MerchantSyntheticPayoutDestinations(r.Context(), payoutUUID(subject))
	writePayoutReceipt(w, receipt, err)
}

func (a Finance) CancelMerchantSyntheticPayout(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	body, err := io.ReadAll(io.LimitReader(r.Body, 1))
	if requestID == uuid.Nil || err != nil || len(body) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.CancelMerchantSyntheticPayout(r.Context(), financequeries.CancelMerchantSyntheticPayoutParams{
		Subject: payoutUUID(subject), RequestID: payoutUUID(requestID),
	})
	if err != nil {
		writeWalletOwnershipError(w, err)
		return
	}
	cancelled := len(receipt) == 0 || string(receipt) == "null"
	httpapi.WriteJSON(w, 200, map[string]any{"requestId": requestID.String(), "cancelled": cancelled})
}
