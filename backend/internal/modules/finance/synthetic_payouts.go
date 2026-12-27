package finance

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func payoutUUID(id uuid.UUID) pgtype.UUID {
	return pgtype.UUID{Bytes: id, Valid: true}
}

func validPayoutCurrency(currency string) bool {
	if len(currency) != 3 {
		return false
	}
	for _, c := range currency {
		if c < 'A' || c > 'Z' {
			return false
		}
	}
	return true
}

func writePayoutReceipt(w http.ResponseWriter, receipt []byte, err error) {
	if err != nil {
		writeWalletOwnershipError(w, err)
		return
	}
	if len(receipt) == 0 || string(receipt) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(receipt))
}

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
	if !rOK || !pOK || !cOK || !idOK || !amountOK || !versionOK || !validPayoutCurrency(currency) ||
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

type payoutDispatch struct {
	RequestID       string `json:"requestId"`
	OwnerSubject    string `json:"ownerSubject"`
	Provider        string `json:"provider"`
	WalletReference string `json:"walletReference"`
	Currency        string `json:"currency"`
	AmountMinor     int64  `json:"amountMinor"`
	Status          string `json:"status"`
}

type payoutIntent struct {
	Provider        string `json:"provider"`
	Reference       string `json:"reference"`
	WalletReference string `json:"walletReference"`
	OwnerSubject    string `json:"ownerSubject"`
	AmountMinor     int64  `json:"amountMinor"`
	Currency        string `json:"currency"`
}

func (a Finance) payoutProviderRequest(r *http.Request, method string, intent payoutIntent) (string, int) {
	if a.providerClient == nil || a.payoutToken == "" {
		return "", 503
	}
	var body io.Reader
	if method == http.MethodPut {
		raw, err := json.Marshal(intent)
		if err != nil {
			return "", 503
		}
		body = bytes.NewReader(raw)
	}
	req, err := http.NewRequestWithContext(r.Context(), method, a.providerOrigin+"/payouts/"+intent.Reference, body)
	if err != nil {
		return "", 503
	}
	req.Header.Set("Authorization", "Bearer "+a.payoutToken)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	response, err := a.providerClient.Do(req)
	if err != nil {
		return "", 503
	}
	defer response.Body.Close()
	if response.StatusCode == 404 && method == http.MethodGet {
		return "", 404
	}
	if response.StatusCode != 200 {
		return "", 503
	}
	raw, err := io.ReadAll(io.LimitReader(response.Body, 4097))
	if err != nil || len(raw) > 4096 {
		return "", 503
	}
	if _, ok := httpapi.DecodeObjectFields(bytes.NewReader(raw), 4096,
		"provider", "reference", "walletReference", "ownerSubject", "amountMinor", "currency", "status"); !ok {
		return "", 503
	}
	var result struct {
		payoutIntent
		Status string `json:"status"`
	}
	if json.Unmarshal(raw, &result) != nil || result.payoutIntent != intent ||
		(result.Status != "pending" && result.Status != "confirmed" && result.Status != "failed") {
		return "", 503
	}
	return result.Status, 200
}

func (a Finance) ReconcileSyntheticPayout(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	a.reconcileSyntheticPayout(w, r, requestID, false)
}

func (a Finance) ReconcileCaptainSyntheticPayout(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	a.reconcileSyntheticPayout(w, r, requestID, true)
}

func (a Finance) reconcileSyntheticPayout(w http.ResponseWriter, r *http.Request, requestID uuid.UUID, captain bool) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if requestID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, err := io.ReadAll(io.LimitReader(r.Body, 1))
	if err != nil || len(body) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	var raw []byte
	if captain {
		raw, err = a.queries.CaptainSyntheticPayoutDispatch(r.Context(), financequeries.CaptainSyntheticPayoutDispatchParams{Subject: payoutUUID(subject), RequestID: payoutUUID(requestID)})
	} else {
		raw, err = a.queries.SyntheticPayoutDispatch(r.Context(), financequeries.SyntheticPayoutDispatchParams{Subject: payoutUUID(subject), RequestID: payoutUUID(requestID)})
	}
	if err != nil || len(raw) == 0 || string(raw) == "null" {
		writePayoutReceipt(w, raw, err)
		return
	}
	var dispatch payoutDispatch
	if json.Unmarshal(raw, &dispatch) != nil || dispatch.RequestID != requestID.String() {
		httpapi.WriteError(w, 503)
		return
	}
	if dispatch.Status == "pending" || dispatch.Status == "rejected" {
		httpapi.WriteError(w, 409)
		return
	}
	if dispatch.Status == "confirmed" || dispatch.Status == "failed" {
		var receipt []byte
		var readErr error
		if captain {
			receipt, readErr = a.queries.OperatorCaptainSyntheticPayout(r.Context(), financequeries.OperatorCaptainSyntheticPayoutParams{Subject: payoutUUID(subject), RequestID: payoutUUID(requestID)})
		} else {
			receipt, readErr = a.queries.OperatorSyntheticPayout(r.Context(), financequeries.OperatorSyntheticPayoutParams{Subject: payoutUUID(subject), RequestID: payoutUUID(requestID)})
		}
		writePayoutReceipt(w, receipt, readErr)
		return
	}
	wallet, walletOK := httpapi.ParseCanonicalUUID(dispatch.WalletReference)
	owner, ownerOK := httpapi.ParseCanonicalUUID(dispatch.OwnerSubject)
	if dispatch.Status != "approved" || !walletOK || !ownerOK ||
		(dispatch.Provider != "synthetic-a" && dispatch.Provider != "synthetic-b") ||
		!validPayoutCurrency(dispatch.Currency) || dispatch.AmountMinor < 1 || dispatch.AmountMinor > 9007199254740991 {
		httpapi.WriteError(w, 503)
		return
	}
	intent := payoutIntent{dispatch.Provider, dispatch.RequestID, dispatch.WalletReference, dispatch.OwnerSubject, dispatch.AmountMinor, dispatch.Currency}
	status, code := a.payoutProviderRequest(r, http.MethodGet, intent)
	if code == 404 {
		// The synthetic provider guarantees a durable, idempotent PUT for this
		// reference. An unknown lookup outcome never authorizes a new dispatch.
		status, code = a.payoutProviderRequest(r, http.MethodPut, intent)
	}
	if code != 200 {
		httpapi.WriteError(w, 503)
		return
	}
	var receipt []byte
	if captain {
		receipt, err = a.queries.ApplyCaptainSyntheticPayoutResult(r.Context(), financequeries.ApplyCaptainSyntheticPayoutResultParams{
			Subject: payoutUUID(subject), RequestID: payoutUUID(requestID), Provider: intent.Provider, WalletRef: payoutUUID(wallet),
			OwnerSubject: payoutUUID(owner), Currency: intent.Currency, Amount: intent.AmountMinor, Status: status,
		})
	} else {
		receipt, err = a.queries.ApplySyntheticPayoutResult(r.Context(), financequeries.ApplySyntheticPayoutResultParams{
			Subject: payoutUUID(subject), RequestID: payoutUUID(requestID), Provider: intent.Provider, WalletRef: payoutUUID(wallet),
			OwnerSubject: payoutUUID(owner), Currency: intent.Currency, Amount: intent.AmountMinor, Status: status,
		})
	}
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
