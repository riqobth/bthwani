package shopping

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"strconv"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
)

var ErrConflict = errors.New("shopping: revision conflict or invalid state")

// Reader abstracts authorized Customer shopping reads for HTTP handlers.
type Reader interface {
	ListCustomerRequests(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]CustomerRequestRecord, error)
}

// Writer abstracts authorized Customer shopping writes for HTTP handlers.
type Writer interface {
	CreateRequest(ctx context.Context, subject, key uuid.UUID, productURL, optionsText string, quantity int64) (RequestResult, error)
	CancelRequest(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64) (int64, error)
}

// Handler serves Customer assisted global shopping read and write endpoints.
type Handler struct {
	reader          Reader
	writer          Writer
	requireCustomer func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func NewHandler(reader Reader, requireCustomer func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Handler {
	return &Handler{reader: reader, requireCustomer: requireCustomer}
}

func (h *Handler) WithWriter(writer Writer) *Handler {
	h.writer = writer
	return h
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

func (h *Handler) HandleCreateRequest(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireCustomer(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if h.writer == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	var req struct {
		RequestID   uuid.UUID `json:"requestId"`
		ProductURL  string    `json:"productUrl"`
		OptionsText string    `json:"optionsText"`
		Quantity    int64     `json:"quantity"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8192)).Decode(&req); err != nil {
		http.Error(w, "invalid body", http.StatusBadRequest)
		return
	}
	if _, err := validateCreation(req.ProductURL, req.OptionsText, req.Quantity); err != nil || req.RequestID == uuid.Nil {
		http.Error(w, "invalid shopping request", http.StatusBadRequest)
		return
	}
	result, err := h.writer.CreateRequest(r.Context(), subject, req.RequestID, req.ProductURL, req.OptionsText, req.Quantity)
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.Is(err, ErrConflict) || (errors.As(err, &pgErr) && pgErr.Code == "PT409") {
			http.Error(w, "conflict", http.StatusConflict)
			return
		}
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusCreated)
	_ = json.NewEncoder(w).Encode(result)
}

func (h *Handler) HandleCancelRequest(w http.ResponseWriter, r *http.Request, requestID int64) {
	subject, ok := h.requireCustomer(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if h.writer == nil || requestID < 1 {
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
	nextRev, err := h.writer.CancelRequest(r.Context(), subject, requestID, req.Revision)
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.Is(err, ErrConflict) || (errors.As(err, &pgErr) && pgErr.Code == "PT409") {
			http.Error(w, "conflict", http.StatusConflict)
			return
		}
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	_ = json.NewEncoder(w).Encode(map[string]any{"id": requestID, "state": StateCancelled, "revision": nextRev})
}
