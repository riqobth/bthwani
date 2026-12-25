package developer

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"strconv"
	"strings"

	"github.com/google/uuid"
)

// Reader abstracts authorized developer-administration reads for HTTP handlers.
type Reader interface {
	ListCredentials(ctx context.Context, subject uuid.UUID, ownerScope *string) ([]CredentialRecord, error)
	ListRedactedDeliveries(ctx context.Context, subject uuid.UUID, endpointID *int64, beforeID *int64) ([]DeliveryRecord, error)
}

// Handler serves Operator developer-administration read endpoints.
type Handler struct {
	reader          Reader
	requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func NewHandler(reader Reader, requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Handler {
	return &Handler{reader: reader, requireOperator: requireOperator}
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
