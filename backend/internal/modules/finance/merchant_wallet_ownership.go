package finance

import (
	"encoding/json"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Finance) RequestMerchantSyntheticWalletChange(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	request, provider, wallet, ok := decodeWalletChangeRequest(w, r)
	if !ok {
		return
	}
	receipt, err := a.queries.RequestMerchantSyntheticWalletChange(r.Context(), financequeries.RequestMerchantSyntheticWalletChangeParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestID: pgtype.UUID{Bytes: request, Valid: true},
		Provider: provider, WalletRef: pgtype.UUID{Bytes: wallet, Valid: true},
	})
	writeWalletChange(w, receipt, err)
}

func (a Finance) GetMerchantSyntheticWalletChange(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if requestID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.MerchantSyntheticWalletChange(r.Context(), financequeries.MerchantSyntheticWalletChangeParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestID: pgtype.UUID{Bytes: requestID, Valid: true},
	})
	writeWalletChange(w, receipt, err)
}

func (a Finance) ListMerchantSyntheticWalletChanges(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	receipts, err := a.queries.MerchantSyntheticWalletChanges(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		writeWalletOwnershipError(w, err)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(receipts))
}

func (a Finance) ListOperatorMerchantSyntheticWalletChanges(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	receipts, err := a.queries.ListMerchantSyntheticWalletChanges(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		writeWalletOwnershipError(w, err)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(receipts))
}

func (a Finance) GetOperatorMerchantSyntheticWalletChange(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if requestID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.OperatorMerchantSyntheticWalletChange(r.Context(), financequeries.OperatorMerchantSyntheticWalletChangeParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestID: pgtype.UUID{Bytes: requestID, Valid: true},
	})
	writeWalletChange(w, receipt, err)
}

func (a Finance) ReviewMerchantSyntheticWalletChange(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	a.reviewWalletChange(w, r, requestID, "merchant")
}
