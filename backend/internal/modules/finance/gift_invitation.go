package finance

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// IssueGiftCreditInvitation returns a secret once. Repeating a request never rotates it.
func (f *Finance) IssueGiftCreditInvitation(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := f.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	gift, ok := parseGiftCreditPathID(r)
	if !ok || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	request, ok := httpapi.ParseCanonicalUUID(fields["requestId"])
	if !ok || request == [16]byte{} {
		httpapi.WriteError(w, 400)
		return
	}
	secret := make([]byte, 32)
	if _, err := rand.Read(secret); err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	digest := sha256.Sum256(secret)
	raw, err := f.queries.IssueGiftCreditInvitation(r.Context(), queries.IssueGiftCreditInvitationParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Gift: gift, RequestKey: pgtype.UUID{Bytes: request, Valid: true}, TokenHash: hex.EncodeToString(digest[:]),
	})
	if !writeGiftInvitationStatus(w, raw, err) {
		return
	}
	var result struct {
		Issued *bool `json:"issued"`
	}
	if json.Unmarshal(raw, &result) != nil || result.Issued == nil {
		httpapi.WriteError(w, 503)
		return
	}
	var token *string
	if *result.Issued {
		value := base64.RawURLEncoding.EncodeToString(secret)
		token = &value
	}
	httpapi.WriteJSON(w, 200, map[string]any{"token": token})
}

// ClaimGiftCreditInvitation binds the linked recipient without moving money.
func (f *Finance) ClaimGiftCreditInvitation(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := f.requireVerifiedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "token")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	token, ok := fields["token"].(string)
	if !ok || len(token) != 43 {
		httpapi.WriteError(w, 400)
		return
	}
	secret, err := base64.RawURLEncoding.DecodeString(token)
	if err != nil || len(secret) != 32 || base64.RawURLEncoding.EncodeToString(secret) != token {
		httpapi.WriteError(w, 400)
		return
	}
	// Commit admission before acquiring any gift locks.
	admission, err := f.queries.AdmitGiftInvitationClaim(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if !writeGiftInvitationStatus(w, admission, err) {
		return
	}
	if string(admission) != "true" {
		httpapi.WriteError(w, 503)
		return
	}
	digest := sha256.Sum256(secret)
	raw, err := f.queries.ClaimGiftCreditInvitation(r.Context(), queries.ClaimGiftCreditInvitationParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TokenHash: hex.EncodeToString(digest[:]),
	})
	if !writeGiftInvitationStatus(w, raw, err) {
		return
	}
	var result struct {
		GiftID int64 `json:"giftId"`
	}
	if json.Unmarshal(raw, &result) != nil || !httpapi.ValidSafeID(result.GiftID) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, map[string]int64{"giftId": result.GiftID})
}

func writeGiftInvitationStatus(w http.ResponseWriter, raw []byte, err error) bool {
	if err != nil {
		httpapi.WriteError(w, 503)
		return false
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
	case "403":
		httpapi.WriteError(w, 403)
	case "404":
		httpapi.WriteError(w, 404)
	case "409":
		httpapi.WriteError(w, 409)
	case "429":
		httpapi.WriteError(w, 429)
	default:
		return true
	}
	return false
}
