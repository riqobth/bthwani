package finance

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type walletOwnershipProof struct {
	RequestID       string `json:"requestId"`
	Provider        string `json:"provider"`
	WalletReference string `json:"walletReference"`
	OwnerSubject    string `json:"ownerSubject"`
	ProofID         string `json:"proofId"`
	Status          string `json:"status"`
	ExpiresAt       string `json:"expiresAt"`
}

func canonicalWalletID(s string) (uuid.UUID, bool) {
	id, err := uuid.Parse(s)
	return id, err == nil && id != uuid.Nil && id.String() == s
}

func validWalletReviewReason(reason string) bool {
	return reason != "" && reason == strings.TrimSpace(reason) && utf8.RuneCountInString(reason) <= 500 &&
		!strings.ContainsFunc(reason, unicode.IsControl)
}

func writeWalletOwnershipError(w http.ResponseWriter, err error) {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		switch pgErr.Code {
		case "42501":
			httpapi.WriteError(w, 403)
			return
		case "22023":
			httpapi.WriteError(w, 400)
			return
		case "23505", "22003":
			httpapi.WriteError(w, 409)
			return
		}
	}
	httpapi.WriteError(w, 503)
}

func writeWalletChange(w http.ResponseWriter, receipt []byte, err error) {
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

func decodeWalletChangeRequest(w http.ResponseWriter, r *http.Request) (uuid.UUID, string, uuid.UUID, bool) {
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return uuid.Nil, "", uuid.Nil, false
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "provider", "walletReference")
	if !ok {
		httpapi.WriteError(w, 400)
		return uuid.Nil, "", uuid.Nil, false
	}
	request, s1 := fields["requestId"].(string)
	provider, s2 := fields["provider"].(string)
	wallet, s3 := fields["walletReference"].(string)
	req, validReq := canonicalWalletID(request)
	wid, validWallet := canonicalWalletID(wallet)
	if !s1 || !s2 || !s3 || !validReq || !validWallet || (provider != "synthetic-a" && provider != "synthetic-b") {
		httpapi.WriteError(w, 400)
		return uuid.Nil, "", uuid.Nil, false
	}
	return req, provider, wid, true
}

func (a Finance) RequestSyntheticWalletChange(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	req, provider, wid, ok := decodeWalletChangeRequest(w, r)
	if !ok {
		return
	}
	receipt, err := a.queries.RequestSyntheticWalletChange(r.Context(), financequeries.RequestSyntheticWalletChangeParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestID: pgtype.UUID{Bytes: req, Valid: true},
		Provider: provider, WalletRef: pgtype.UUID{Bytes: wid, Valid: true},
	})
	writeWalletChange(w, receipt, err)
}

func (a Finance) GetCustomerSyntheticWalletChange(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if requestID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.CustomerSyntheticWalletChange(r.Context(), financequeries.CustomerSyntheticWalletChangeParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestID: pgtype.UUID{Bytes: requestID, Valid: true},
	})
	writeWalletChange(w, receipt, err)
}

func (a Finance) ListOperatorSyntheticWalletChanges(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	receipts, err := a.queries.ListSyntheticWalletChanges(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		writeWalletOwnershipError(w, err)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(receipts))
}

func (a Finance) readWalletOwnershipProof(ctx context.Context, requestID uuid.UUID) (walletOwnershipProof, int) {
	var proof walletOwnershipProof
	if a.providerClient == nil {
		return proof, 503
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, a.providerOrigin+"/ownership/"+requestID.String(), nil)
	if err != nil {
		return proof, 503
	}
	req.Header.Set("Authorization", "Bearer "+a.providerToken)
	response, err := a.providerClient.Do(req)
	if err != nil {
		return proof, 503
	}
	defer response.Body.Close()
	if response.StatusCode == 404 {
		return proof, 409
	}
	if response.StatusCode != 200 {
		return proof, 503
	}
	raw, err := io.ReadAll(io.LimitReader(response.Body, 4097))
	if err != nil || len(raw) > 4096 {
		return proof, 503
	}
	if _, ok := httpapi.DecodeObjectFields(strings.NewReader(string(raw)), 4096, "requestId", "provider", "walletReference", "ownerSubject", "proofId", "status", "expiresAt"); !ok {
		return proof, 503
	}
	dec := json.NewDecoder(strings.NewReader(string(raw)))
	dec.DisallowUnknownFields()
	if dec.Decode(&proof) != nil || dec.Decode(new(any)) != io.EOF {
		return proof, 503
	}
	_, walletOK := canonicalWalletID(proof.WalletReference)
	_, subjectOK := canonicalWalletID(proof.OwnerSubject)
	_, proofOK := canonicalWalletID(proof.ProofID)
	_, expiryErr := time.Parse(time.RFC3339Nano, proof.ExpiresAt)
	if proof.RequestID != requestID.String() || !walletOK || !subjectOK || !proofOK ||
		(proof.Provider != "synthetic-a" && proof.Provider != "synthetic-b") ||
		(proof.Status != "verified" && proof.Status != "pending" && proof.Status != "failed") || expiryErr != nil {
		return proof, 503
	}
	if proof.Status != "verified" {
		return proof, 409
	}
	return proof, 200
}

func (a Finance) ReviewSyntheticWalletChange(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	a.reviewWalletChange(w, r, requestID, "customer")
}

func (a Finance) reviewWalletChange(w http.ResponseWriter, r *http.Request, requestID uuid.UUID, role string) {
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
	subjectID := pgtype.UUID{Bytes: subject, Valid: true}
	reqID := pgtype.UUID{Bytes: requestID, Valid: true}
	authorized, err := a.queries.AuthorizeSyntheticWalletReviewer(r.Context(), subjectID)
	if err != nil {
		writeWalletOwnershipError(w, err)
		return
	}
	if !authorized {
		httpapi.WriteError(w, 403)
		return
	}
	var saved []byte
	if role == "captain" {
		saved, err = a.queries.OperatorCaptainSyntheticWalletChange(r.Context(), financequeries.OperatorCaptainSyntheticWalletChangeParams{Subject: subjectID, RequestID: reqID})
	} else if role == "merchant" {
		saved, err = a.queries.OperatorMerchantSyntheticWalletChange(r.Context(), financequeries.OperatorMerchantSyntheticWalletChangeParams{Subject: subjectID, RequestID: reqID})
	} else {
		saved, err = a.queries.OperatorSyntheticWalletChange(r.Context(), financequeries.OperatorSyntheticWalletChangeParams{Subject: subjectID, RequestID: reqID})
	}
	if err != nil {
		writeWalletOwnershipError(w, err)
		return
	}
	if len(saved) == 0 || string(saved) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var current struct {
		Status string `json:"status"`
	}
	if json.Unmarshal(saved, &current) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	args := financequeries.ReviewSyntheticWalletChangeParams{Subject: subjectID, RequestID: reqID, Decision: map[string]string{"approve": "approved", "reject": "rejected"}[decision], Reason: reason}
	if decision == "approve" && current.Status == "pending" {
		proof, status := a.readWalletOwnershipProof(r.Context(), requestID)
		if status != 200 {
			httpapi.WriteError(w, status)
			return
		}
		proofID, _ := canonicalWalletID(proof.ProofID)
		proofSubject, _ := canonicalWalletID(proof.OwnerSubject)
		wallet, _ := canonicalWalletID(proof.WalletReference)
		expires, _ := time.Parse(time.RFC3339Nano, proof.ExpiresAt)
		args.ProofID = pgtype.UUID{Bytes: proofID, Valid: true}
		args.ProofSubject = pgtype.UUID{Bytes: proofSubject, Valid: true}
		args.ProofProvider = pgtype.Text{String: proof.Provider, Valid: true}
		args.ProofWallet = pgtype.UUID{Bytes: wallet, Valid: true}
		args.ProofExpires = pgtype.Timestamptz{Time: expires, Valid: true}
	}
	var receipt []byte
	if role == "captain" {
		receipt, err = a.queries.ReviewCaptainSyntheticWalletChange(r.Context(), financequeries.ReviewCaptainSyntheticWalletChangeParams(args))
	} else if role == "merchant" {
		receipt, err = a.queries.ReviewMerchantSyntheticWalletChange(r.Context(), financequeries.ReviewMerchantSyntheticWalletChangeParams(args))
	} else {
		receipt, err = a.queries.ReviewSyntheticWalletChange(r.Context(), args)
	}
	writeWalletChange(w, receipt, err)
}

func (a Finance) ListCustomerSyntheticWalletChanges(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	receipts, err := a.queries.CustomerSyntheticWalletChanges(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		writeWalletOwnershipError(w, err)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(receipts))
}

func (a Finance) GetOperatorSyntheticWalletChange(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if requestID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.OperatorSyntheticWalletChange(r.Context(), financequeries.OperatorSyntheticWalletChangeParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestID: pgtype.UUID{Bytes: requestID, Valid: true},
	})
	writeWalletChange(w, receipt, err)
}
