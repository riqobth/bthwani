package shopping

import (
	"context"
	"encoding/json"
	"net/http"
	"strconv"
	"strings"

	"github.com/google/uuid"
)

// Reader abstracts authorized Customer shopping reads for HTTP handlers.
type Reader interface {
	ListCustomerRequests(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]CustomerRequestRecord, error)
}

// Handler serves Customer assisted global shopping read endpoints.
type Handler struct {
	reader          Reader
	requireCustomer func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func NewHandler(reader Reader, requireCustomer func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Handler {
	return &Handler{reader: reader, requireCustomer: requireCustomer}
}

func (h *Handler) HandleListCustomerRequests(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireCustomer(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	var before *int64
	if raw := strings.TrimSpace(r.URL.Query().Get("before")); raw != "" {
		v, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || v < 1 {
			http.Error(w, "invalid before", http.StatusBadRequest)
			return
		}
		before = &v
	}
	rows, err := h.reader.ListCustomerRequests(r.Context(), subject, before)
	if err != nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	if rows == nil {
		rows = []CustomerRequestRecord{}
	}
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	_ = json.NewEncoder(w).Encode(map[string]any{"items": rows})
}
