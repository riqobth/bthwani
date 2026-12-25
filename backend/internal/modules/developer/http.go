package developer

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
)

// Reader abstracts authorized developer-administration reads for HTTP handlers.
type Reader interface {
	ListCredentials(ctx context.Context, subject uuid.UUID, ownerScope *string) ([]CredentialRecord, error)
	ListRedactedDeliveries(ctx context.Context, subject uuid.UUID, endpointID *int64, beforeID *int64) ([]DeliveryRecord, error)
}

// Writer abstracts authorized developer-administration writes for HTTP handlers.
type Writer interface {
	CreateCredential(ctx context.Context, subject uuid.UUID, ownerScope string, cred Credential, expiresAt *time.Time) (int64, error)
	RevokeCredential(ctx context.Context, subject uuid.UUID, credentialID, expectedRevision int64) (int64, error)
	CreateWebhookEndpoint(ctx context.Context, subject uuid.UUID, ownerScope, destinationURL string, events []string, signingSecretHash string) (int64, error)
}

// Handler serves Operator developer-administration read and write endpoints.
type Handler struct {
	reader          Reader
	writer          Writer
	requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func NewHandler(reader Reader, requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Handler {
	return &Handler{reader: reader, requireOperator: requireOperator}
}

func (h *Handler) WithWriter(writer Writer) *Handler {
	h.writer = writer
	return h
}

func (h *Handler) HandleListCredentials(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	var ownerScope *string
	if raw := strings.TrimSpace(r.URL.Query().Get("ownerScope")); raw != "" {
		if len(raw) > 128 {
			http.Error(w, "invalid ownerScope", http.StatusBadRequest)
			return
		}
		ownerScope = &raw
	}
	rows, err := h.reader.ListCredentials(r.Context(), subject, ownerScope)
	if err != nil {
		if errors.Is(err, ErrAccessDenied) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	if rows == nil {
		rows = []CredentialRecord{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": rows})
}

func (h *Handler) HandleListDeliveries(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	endpointID, ok := parseOptionalPositiveInt64(r.URL.Query().Get("endpointId"))
	if !ok {
		http.Error(w, "invalid endpointId", http.StatusBadRequest)
		return
	}
	beforeID, ok := parseOptionalPositiveInt64(r.URL.Query().Get("before"))
	if !ok {
		http.Error(w, "invalid before", http.StatusBadRequest)
		return
	}
	rows, err := h.reader.ListRedactedDeliveries(r.Context(), subject, endpointID, beforeID)
	if err != nil {
		if errors.Is(err, ErrAccessDenied) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	if rows == nil {
		rows = []DeliveryRecord{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": rows})
}

func parseOptionalPositiveInt64(raw string) (*int64, bool) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return nil, true
	}
	v, err := strconv.ParseInt(raw, 10, 64)
	if err != nil || v < 1 {
		return nil, false
	}
	return &v, true
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func (h *Handler) HandleCreateCredential(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if h.writer == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	var req struct {
		OwnerScope string     `json:"ownerScope"`
		Scopes     []string   `json:"scopes"`
		ExpiresAt  *time.Time `json:"expiresAt"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16384)).Decode(&req); err != nil {
		http.Error(w, "invalid body", http.StatusBadRequest)
		return
	}
	req.OwnerScope = strings.TrimSpace(req.OwnerScope)
	if req.OwnerScope == "" || len(req.OwnerScope) > 128 {
		http.Error(w, "invalid ownerScope", http.StatusBadRequest)
		return
	}
	token, cred, err := GenerateCredential(req.Scopes)
	if err != nil {
		http.Error(w, "invalid scopes", http.StatusBadRequest)
		return
	}
	id, err := h.writer.CreateCredential(r.Context(), subject, req.OwnerScope, cred, req.ExpiresAt)
	if err != nil {
		if errors.Is(err, ErrAccessDenied) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{
		"id":         id,
		"ownerScope": req.OwnerScope,
		"keyPrefix":  cred.KeyPrefix,
		"scopes":     cred.Scopes,
		"token":      token,
		"revision":   1,
	})
}

func (h *Handler) HandleRevokeCredential(w http.ResponseWriter, r *http.Request, credentialID int64) {
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if h.writer == nil || credentialID < 1 {
		http.Error(w, "invalid request", http.StatusBadRequest)
		return
	}
	var req struct {
		Revision int64 `json:"revision"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&req); err != nil || req.Revision < 1 {
		http.Error(w, "invalid revision", http.StatusBadRequest)
		return
	}
	nextRev, err := h.writer.RevokeCredential(r.Context(), subject, credentialID, req.Revision)
	if err != nil {
		if errors.Is(err, ErrAccessDenied) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		if errors.Is(err, ErrConflict) {
			http.Error(w, "conflict", http.StatusConflict)
			return
		}
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"id": credentialID, "state": "revoked", "revision": nextRev})
}

func (h *Handler) HandleCreateWebhookEndpoint(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if h.writer == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	var req struct {
		OwnerScope string   `json:"ownerScope"`
		URL        string   `json:"url"`
		Events     []string `json:"events"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16384)).Decode(&req); err != nil {
		http.Error(w, "invalid body", http.StatusBadRequest)
		return
	}
	req.OwnerScope = strings.TrimSpace(req.OwnerScope)
	if req.OwnerScope == "" || len(req.OwnerScope) > 128 || len(req.Events) == 0 || len(req.Events) > 64 {
		http.Error(w, "invalid webhook input", http.StatusBadRequest)
		return
	}
	if _, err := ValidateWebhookDestination(req.URL, false); err != nil {
		http.Error(w, "invalid destination", http.StatusBadRequest)
		return
	}
	raw := make([]byte, SecretBytes)
	if _, err := rand.Read(raw); err != nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	signingSecret := "whsec_" + hex.EncodeToString(raw)
	id, err := h.writer.CreateWebhookEndpoint(r.Context(), subject, req.OwnerScope, req.URL, req.Events, HashSecret(signingSecret))
	if err != nil {
		if errors.Is(err, ErrAccessDenied) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		if errors.Is(err, ErrInvalidDestination) {
			http.Error(w, "invalid destination", http.StatusBadRequest)
			return
		}
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{
		"id":            id,
		"ownerScope":    req.OwnerScope,
		"url":           req.URL,
		"events":        req.Events,
		"signingSecret": signingSecret,
		"revision":      1,
	})
}
