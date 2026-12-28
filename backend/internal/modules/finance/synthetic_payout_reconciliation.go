package finance

import (
	"encoding/json"
	"io"
	"net/http"

	"github.com/google/uuid"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type payoutDispatch struct {
	RequestID       string `json:"requestId"`
	OwnerSubject    string `json:"ownerSubject"`
	Provider        string `json:"provider"`
	WalletReference string `json:"walletReference"`
	Currency        string `json:"currency"`
	AmountMinor     int64  `json:"amountMinor"`
	Status          string `json:"status"`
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
		!httpapi.ValidCurrencyCodeSyntax(dispatch.Currency) || dispatch.AmountMinor < 1 || dispatch.AmountMinor > 9007199254740991 {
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
