package shopping

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

var ErrConflict = errors.New("shopping: revision conflict or invalid state")

// Reader abstracts authorized Customer shopping reads for HTTP handlers.
type Reader interface {
	ListCustomerRequests(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]CustomerRequestRecord, error)
	ListOperatorRequests(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]CustomerRequestRecord, error)
	CustomerRequestByKey(ctx context.Context, subject, key uuid.UUID) (CustomerRequestRecord, error)
	OperatorPurchase(ctx context.Context, subject uuid.UUID, id int64) (PurchaseRecord, error)
	ListHubRequests(ctx context.Context, subject uuid.UUID, before *int64) ([]HubRequest, error)
}

func (h *Handler) HandleCustomerRequestByKey(w http.ResponseWriter, r *http.Request, key uuid.UUID) {
	subject, ok := h.requireCustomer(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if key == uuid.Nil {
		http.Error(w, "invalid key", http.StatusBadRequest)
		return
	}
	result, err := h.reader.CustomerRequestByKey(r.Context(), subject, key)
	if errors.Is(err, pgx.ErrNoRows) {
		http.Error(w, "not found", http.StatusNotFound)
		return
	}
	if err != nil {
		writeFailure(w, err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(result)
}

// Writer abstracts authorized Customer shopping writes for HTTP handlers.
type Writer interface {
	CreateRequestForSite(ctx context.Context, subject, key uuid.UUID, productURL, optionsText string, quantity int64, destination DestinationInput, site int64) (RequestResult, error)
	AttachDestination(ctx context.Context, subject uuid.UUID, id, revision int64, destination DestinationInput) (int64, error)
	CancelRequest(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64) (int64, error)
	IssueQuote(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64, q Quote) (int64, error)
	AcceptQuote(ctx context.Context, subject uuid.UUID, requestID, expectedRevision, quoteRevision int64) (int64, error)
	BeginPurchase(ctx context.Context, subject uuid.UUID, id, revision int64, command uuid.UUID) (int64, error)
	RecordPurchaseOutcome(ctx context.Context, subject uuid.UUID, id, revision int64, command uuid.UUID, outcome PurchaseOutcome, ref, diagnostic *string) (int64, error)
	RecordHubReceipt(ctx context.Context, subject uuid.UUID, id, revision int64, note string) (int64, error)
}

// GroupSiteStore abstracts authorized shopping group and site database queries for HTTP handlers.
type GroupSiteStore interface {
	ListSites(ctx context.Context, subject any, operator bool) ([]byte, error)
	SaveSite(ctx context.Context, subject uuid.UUID, id int64, key, revision any, name, domain string, active bool) ([]byte, error)
	ListGroupCandidates(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error)
	ListGroupReadyRequests(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error)
	ListGroups(ctx context.Context, subject uuid.UUID, audience string, beforeID *int64) ([]byte, error)
	CreateGroup(ctx context.Context, subject, key uuid.UUID, captain, vehicle, selectionRev, identityRev int64, requests []byte) ([]byte, error)
	RespondGroup(ctx context.Context, subject, key uuid.UUID, id, expectedRev int64, action string) ([]byte, error)
	CancelGroupItem(ctx context.Context, subject, key uuid.UUID, id, requestID, expectedGroup, expectedItem int64) ([]byte, error)
	ActGroupItem(ctx context.Context, subject, key uuid.UUID, id, requestID, expectedGroup, expectedItem int64, action string, note *string) ([]byte, error)
	CaptainGroupItemDetails(ctx context.Context, subject uuid.UUID, id, requestID int64) ([]byte, error)
	ConfirmGroupDelivery(ctx context.Context, subject, key uuid.UUID, id, requestID, expectedItem int64, proof string) ([]byte, error)
	CustomerGroupDeliveries(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error)
	ListGroupHubItems(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error)
	ListLegacyGroups(ctx context.Context, subject uuid.UUID) ([]byte, error)
	ResolveLegacyGroup(ctx context.Context, subject, key uuid.UUID, id, expectedRev int64, note string) ([]byte, error)
	ConfirmLegacyDelivery(ctx context.Context, subject, key uuid.UUID, id, expectedRev int64) ([]byte, error)
}

// Handler serves Customer assisted global shopping read and write endpoints.
type Handler struct {
	reader          Reader
	groups          GroupSiteStore
	writer          Writer
	requireCustomer func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func NewHandler(reader Reader, requireCustomer func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Handler {
	return &Handler{reader: reader, requireCustomer: requireCustomer}
}

func (h *Handler) WithWriter(writer Writer) *Handler {
	h.writer = writer
	return h
}

func (h *Handler) WithOperator(require func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Handler {
	h.requireOperator = require
	return h
}

func writeFailure(w http.ResponseWriter, err error) {
	var pgErr *pgconn.PgError
	if errors.Is(err, ErrConflict) || (errors.As(err, &pgErr) && (pgErr.Code == "PT409" || pgErr.Code == "40001")) {
		http.Error(w, "conflict", http.StatusConflict)
	} else if errors.As(err, &pgErr) && pgErr.Code == "22023" {
		http.Error(w, "invalid request", http.StatusBadRequest)
	} else if errors.As(err, &pgErr) && pgErr.Code == "42501" {
		http.Error(w, "forbidden", http.StatusForbidden)
	} else {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
	}
}

func (h *Handler) HandleListCustomerRequests(w http.ResponseWriter, r *http.Request) {
	h.listRequests(w, r, false)
}

func (h *Handler) listRequests(w http.ResponseWriter, r *http.Request, operator bool) {
	require := h.requireCustomer
	if operator {
		require = h.requireOperator
	}
	if require == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	subject, ok := require(w, r)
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
	var rows []CustomerRequestRecord
	var err error
	if operator {
		rows, err = h.reader.ListOperatorRequests(r.Context(), subject, before)
	} else {
		rows, err = h.reader.ListCustomerRequests(r.Context(), subject, before)
	}
	if err != nil {
		writeFailure(w, err)
		return
	}
	if rows == nil {
		rows = []CustomerRequestRecord{}
	}
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	_ = json.NewEncoder(w).Encode(map[string]any{"items": rows})
}

func (h *Handler) HandleQuote(w http.ResponseWriter, r *http.Request, id int64, operator bool) {
	require := h.requireCustomer
	if operator {
		require = h.requireOperator
	}
	if require == nil || h.writer == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	subject, ok := require(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if id < 1 || id > 9007199254740991 {
		http.Error(w, "invalid request", http.StatusBadRequest)
		return
	}
	var input struct {
		Revision      int64 `json:"revision"`
		QuoteRevision int64 `json:"quoteRevision"`
		Quote         Quote `json:"quote"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8192)).Decode(&input); err != nil ||
		input.Revision < 1 || input.Revision > 9007199254740991 {
		http.Error(w, "invalid request", http.StatusBadRequest)
		return
	}
	var revision int64
	var err error
	state := StateAccepted
	if operator {
		if _, err := input.Quote.TotalMinor(); err != nil || input.Quote.EstimatedDeliveryAt == nil || input.Quote.Revision > 9007199254740991 ||
			input.Quote.ExpiresAt.Before(time.Unix(1, 0)) {
			http.Error(w, "invalid quote", http.StatusBadRequest)
			return
		}
		revision, err = h.writer.IssueQuote(r.Context(), subject, id, input.Revision, input.Quote)
		state = StateQuoted
	} else {
		if input.QuoteRevision < 1 || input.QuoteRevision > 9007199254740991 {
			http.Error(w, "invalid quote revision", http.StatusBadRequest)
			return
		}
		revision, err = h.writer.AcceptQuote(r.Context(), subject, id, input.Revision, input.QuoteRevision)
	}
	if err != nil {
		writeFailure(w, err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(RequestResult{ID: id, State: state, Revision: revision})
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
	req, valid := decodeCreateRequest(r)
	if !valid {
		http.Error(w, "invalid shopping request", http.StatusBadRequest)
		return
	}
	result, err := h.writer.CreateRequestForSite(r.Context(), subject, req.RequestID, req.ProductURL, req.OptionsText, req.Quantity, req.Destination, req.SiteID)
	if err != nil {
		writeFailure(w, err)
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
		if errors.Is(err, ErrConflict) || (errors.As(err, &pgErr) && (pgErr.Code == "PT409" || pgErr.Code == "40001")) {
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
