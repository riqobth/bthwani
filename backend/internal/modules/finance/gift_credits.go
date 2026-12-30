package finance

import (
	"context"
	"encoding/json"
	"net/http"
	"strconv"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const (
	giftCreditMaxSafeID = int64(9007199254740991)
	giftCreditMaxReason = 240
)

// IssueGiftCreditParams mirrors finance.issue_gift_credit arguments.
type IssueGiftCreditParams struct {
	Subject           uuid.UUID
	RequestKey        uuid.UUID
	RecipientPersonID *int64
	AmountMinor       int64
	DiscountMinor     int64
	Currency          string
	EligibleStoreIDs  []int64
}

// VerifyGiftCreditRecipientParams mirrors finance.verify_gift_credit_recipient arguments.
type VerifyGiftCreditRecipientParams struct {
	Subject           uuid.UUID
	GiftCreditID      int64
	RequestKey        uuid.UUID
	RecipientPersonID int64
}

// RedeemGiftCreditParams mirrors finance.redeem_gift_credit arguments.
type RedeemGiftCreditParams struct {
	Subject      uuid.UUID
	GiftCreditID int64
	RequestKey   uuid.UUID
	AmountMinor  int64
	StoreID      *int64
	OrderID      *int64
}

// CancelGiftCreditParams mirrors finance.cancel_gift_credit arguments.
type CancelGiftCreditParams struct {
	Subject      uuid.UUID
	GiftCreditID int64
	RequestKey   uuid.UUID
	Reason       *string
}

// ReadGiftCreditParams mirrors finance.read_gift_credit arguments.
type ReadGiftCreditParams struct {
	Subject      uuid.UUID
	GiftCreditID int64
}

// GiftCreditStore defines the persistence contract backed by finance.gift_credits SQL routines.
type GiftCreditStore interface {
	IssueGiftCredit(ctx context.Context, params IssueGiftCreditParams) ([]byte, error)
	VerifyGiftCreditRecipient(ctx context.Context, params VerifyGiftCreditRecipientParams) ([]byte, error)
	RedeemGiftCredit(ctx context.Context, params RedeemGiftCreditParams) ([]byte, error)
	CancelGiftCredit(ctx context.Context, params CancelGiftCreditParams) ([]byte, error)
	ReadGiftCredit(ctx context.Context, params ReadGiftCreditParams) ([]byte, error)
}

// GiftCreditHandler serves gift-credit lifecycle endpoints.
type GiftCreditHandler struct {
	store                GiftCreditStore
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

// NewGiftCreditHandler constructs a GiftCreditHandler with strict auth and store dependencies.
func NewGiftCreditHandler(
	store GiftCreditStore,
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool),
) *GiftCreditHandler {
	return &GiftCreditHandler{
		store:                store,
		requireLinkedSubject: requireLinkedSubject,
	}
}

type sqlGiftCreditStore struct {
	queries *queries.Queries
}

func (s sqlGiftCreditStore) IssueGiftCredit(ctx context.Context, p IssueGiftCreditParams) ([]byte, error) {
	var rec pgtype.Int8
	if p.RecipientPersonID != nil {
		rec = pgtype.Int8{Int64: *p.RecipientPersonID, Valid: true}
	}
	return s.queries.IssueGiftCredit(ctx, queries.IssueGiftCreditParams{
		Subject:           pgtype.UUID{Bytes: p.Subject, Valid: true},
		RequestKey:        pgtype.UUID{Bytes: p.RequestKey, Valid: true},
		RecipientPersonID: rec,
		AmountMinor:       p.AmountMinor,
		DiscountMinor:     p.DiscountMinor,
		Currency:          p.Currency,
		EligibleStoreIds:  p.EligibleStoreIDs,
	})
}

func (s sqlGiftCreditStore) VerifyGiftCreditRecipient(ctx context.Context, p VerifyGiftCreditRecipientParams) ([]byte, error) {
	return s.queries.VerifyGiftCreditRecipient(ctx, queries.VerifyGiftCreditRecipientParams{
		Subject:           pgtype.UUID{Bytes: p.Subject, Valid: true},
		GiftCreditID:      p.GiftCreditID,
		RequestKey:        pgtype.UUID{Bytes: p.RequestKey, Valid: true},
		RecipientPersonID: p.RecipientPersonID,
	})
}

func (s sqlGiftCreditStore) RedeemGiftCredit(ctx context.Context, p RedeemGiftCreditParams) ([]byte, error) {
	var storeID, orderID pgtype.Int8
	if p.StoreID != nil {
		storeID = pgtype.Int8{Int64: *p.StoreID, Valid: true}
	}
	if p.OrderID != nil {
		orderID = pgtype.Int8{Int64: *p.OrderID, Valid: true}
	}
	return s.queries.RedeemGiftCredit(ctx, queries.RedeemGiftCreditParams{
		Subject:      pgtype.UUID{Bytes: p.Subject, Valid: true},
		GiftCreditID: p.GiftCreditID,
		RequestKey:   pgtype.UUID{Bytes: p.RequestKey, Valid: true},
		AmountMinor:  p.AmountMinor,
		StoreID:      storeID,
		OrderID:      orderID,
	})
}

func (s sqlGiftCreditStore) CancelGiftCredit(ctx context.Context, p CancelGiftCreditParams) ([]byte, error) {
	var reason pgtype.Text
	if p.Reason != nil {
		reason = pgtype.Text{String: *p.Reason, Valid: true}
	}
	return s.queries.CancelGiftCredit(ctx, queries.CancelGiftCreditParams{
		Subject:      pgtype.UUID{Bytes: p.Subject, Valid: true},
		GiftCreditID: p.GiftCreditID,
		RequestKey:   pgtype.UUID{Bytes: p.RequestKey, Valid: true},
		Reason:       reason,
	})
}

func (s sqlGiftCreditStore) ReadGiftCredit(ctx context.Context, p ReadGiftCreditParams) ([]byte, error) {
	return s.queries.ReadGiftCredit(ctx, queries.ReadGiftCreditParams{
		Subject:      pgtype.UUID{Bytes: p.Subject, Valid: true},
		GiftCreditID: p.GiftCreditID,
	})
}

// GiftCreditHandler returns the wired handler for OpenAPI ServerInterface delegation.
func (f *Finance) GiftCreditHandler() *GiftCreditHandler {
	var store GiftCreditStore
	if f.queries != nil {
		store = sqlGiftCreditStore{queries: f.queries}
	}
	return NewGiftCreditHandler(store, f.requireLinkedSubject)
}

// RegisterGiftCreditRoutes mounts the five gift-credit HTTP routes on mux.
func (f *Finance) RegisterGiftCreditRoutes(mux *http.ServeMux, store GiftCreditStore) {
	if store == nil && f.queries != nil {
		store = sqlGiftCreditStore{queries: f.queries}
	}
	h := NewGiftCreditHandler(store, f.requireLinkedSubject)
	h.RegisterRoutes(mux)
}

// RegisterRoutes mounts the five gift-credit HTTP routes on mux.
func (h *GiftCreditHandler) RegisterRoutes(mux *http.ServeMux) {
	mux.HandleFunc("POST /finance/gift-credits", h.Issue)
	mux.HandleFunc("GET /finance/gift-credits/{id}", h.Read)
	mux.HandleFunc("POST /finance/gift-credits/{id}/verify-recipient", h.VerifyRecipient)
	mux.HandleFunc("POST /finance/gift-credits/{id}/redeem", h.Redeem)
	mux.HandleFunc("POST /finance/gift-credits/{id}/cancel", h.Cancel)
}

func parseGiftCreditPathID(r *http.Request) (int64, bool) {
	raw := r.PathValue("id")
	if raw == "" {
		return 0, false
	}
	id, err := strconv.ParseInt(raw, 10, 64)
	if err != nil || id < 1 || id > giftCreditMaxSafeID || strconv.FormatInt(id, 10) != raw {
		return 0, false
	}
	return id, true
}

func writeGiftCreditStatus(w http.ResponseWriter, raw []byte, err error) bool {
	if err != nil {
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return false
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, http.StatusBadRequest)
		return false
	case "403":
		httpapi.WriteError(w, http.StatusForbidden)
		return false
	case "404":
		httpapi.WriteError(w, http.StatusNotFound)
		return false
	case "409":
		httpapi.WriteError(w, http.StatusConflict)
		return false
	case "503":
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return false
	}
	if len(raw) == 0 || !json.Valid(raw) {
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return false
	}
	return true
}

// Only database command outcomes can certify a durable rejection. Request
// parsing, authentication and transport failures never carry this header.
func writeGiftCreditCommandStatus(w http.ResponseWriter, raw []byte, err error) bool {
	if err == nil {
		switch string(raw) {
		case "400", "403", "404", "409":
			w.Header().Set("X-Gift-Request-Fenced", "true")
		}
	}
	return writeGiftCreditStatus(w, raw, err)
}

func writeGiftCreditJSON(w http.ResponseWriter, status int, raw []byte) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_, _ = w.Write(raw)
}

func parseOptionalStoreIDs(v any) ([]int64, bool) {
	if v == nil {
		return nil, true
	}
	list, ok := v.([]any)
	if !ok || len(list) == 0 {
		return nil, false
	}
	out := make([]int64, 0, len(list))
	for _, item := range list {
		id, idOK := httpapi.ParseStrictInt64(item, 1, giftCreditMaxSafeID)
		if !idOK {
			return nil, false
		}
		out = append(out, id)
	}
	return out, true
}

func (h *GiftCreditHandler) Issue(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	if h.store == nil || h.requireLinkedSubject == nil {
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return
	}
	subject, ok := h.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptionalNullable(
		r.Body,
		4096,
		[]string{"requestId", "amountMinor", "currency"},
		[]string{"recipientPersonId", "recipientVerified", "discountMinor", "eligibleStoreIds"},
		[]string{"recipientPersonId", "eligibleStoreIds"},
	)
	if !ok {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	// Older Customer builds send explicit false when issuing a pending gift.
	if legacy, present := fields["recipientVerified"]; present && legacy != false {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	reqID, reqOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	amount, amtOK := httpapi.ParseStrictInt64(fields["amountMinor"], 1, giftCreditMaxSafeID)
	currency, curOK := fields["currency"].(string)
	if !reqOK || reqID == uuid.Nil || !amtOK || !curOK || !httpapi.ValidCurrencyCodeSyntax(currency) {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}

	var recipientID *int64
	if raw, present := fields["recipientPersonId"]; present && raw != nil {
		id, idOK := httpapi.ParseStrictInt64(raw, 1, giftCreditMaxSafeID)
		if !idOK {
			httpapi.WriteError(w, http.StatusBadRequest)
			return
		}
		recipientID = &id
	}

	// Decision #135: no general discounts on gift-credit purchase.
	var discount int64
	if raw, present := fields["discountMinor"]; present {
		d, dOK := httpapi.ParseStrictInt64(raw, 0, giftCreditMaxSafeID)
		if !dOK || d != 0 {
			httpapi.WriteError(w, http.StatusBadRequest)
			return
		}
		discount = d
	}

	var eligibleStoreIDs []int64
	if raw, present := fields["eligibleStoreIds"]; present {
		ids, idsOK := parseOptionalStoreIDs(raw)
		if !idsOK {
			httpapi.WriteError(w, http.StatusBadRequest)
			return
		}
		eligibleStoreIDs = ids
	}

	raw, err := h.store.IssueGiftCredit(r.Context(), IssueGiftCreditParams{
		Subject:           subject,
		RequestKey:        reqID,
		RecipientPersonID: recipientID,
		AmountMinor:       amount,
		DiscountMinor:     discount,
		Currency:          currency,
		EligibleStoreIDs:  eligibleStoreIDs,
	})
	if !writeGiftCreditCommandStatus(w, raw, err) {
		return
	}
	writeGiftCreditJSON(w, http.StatusCreated, raw)
}

func (h *GiftCreditHandler) Read(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	if h.store == nil || h.requireLinkedSubject == nil {
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return
	}
	subject, ok := h.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	id, ok := parseGiftCreditPathID(r)
	if !ok {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	raw, err := h.store.ReadGiftCredit(r.Context(), ReadGiftCreditParams{
		Subject:      subject,
		GiftCreditID: id,
	})
	if !writeGiftCreditStatus(w, raw, err) {
		return
	}
	writeGiftCreditJSON(w, http.StatusOK, raw)
}

func (h *GiftCreditHandler) VerifyRecipient(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	if h.store == nil || h.requireLinkedSubject == nil {
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return
	}
	subject, ok := h.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	id, ok := parseGiftCreditPathID(r)
	if !ok {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "recipientPersonId")
	if !ok {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	reqID, reqOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	recipientID, recOK := httpapi.ParseStrictInt64(fields["recipientPersonId"], 1, giftCreditMaxSafeID)
	if !reqOK || reqID == uuid.Nil || !recOK {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	raw, err := h.store.VerifyGiftCreditRecipient(r.Context(), VerifyGiftCreditRecipientParams{
		Subject:           subject,
		GiftCreditID:      id,
		RequestKey:        reqID,
		RecipientPersonID: recipientID,
	})
	if !writeGiftCreditCommandStatus(w, raw, err) {
		return
	}
	writeGiftCreditJSON(w, http.StatusOK, raw)
}

func (h *GiftCreditHandler) Redeem(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	if h.store == nil || h.requireLinkedSubject == nil {
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return
	}
	subject, ok := h.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	id, ok := parseGiftCreditPathID(r)
	if !ok {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptionalNullable(
		r.Body,
		4096,
		[]string{"requestId", "amountMinor"},
		[]string{"storeId", "orderId"},
		[]string{"storeId", "orderId"},
	)
	if !ok {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	reqID, reqOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	amount, amtOK := httpapi.ParseStrictInt64(fields["amountMinor"], 1, giftCreditMaxSafeID)
	if !reqOK || reqID == uuid.Nil || !amtOK {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}

	var storeID *int64
	if raw, present := fields["storeId"]; present && raw != nil {
		v, vOK := httpapi.ParseStrictInt64(raw, 1, giftCreditMaxSafeID)
		if !vOK {
			httpapi.WriteError(w, http.StatusBadRequest)
			return
		}
		storeID = &v
	}

	var orderID *int64
	if raw, present := fields["orderId"]; present && raw != nil {
		v, vOK := httpapi.ParseStrictInt64(raw, 1, giftCreditMaxSafeID)
		if !vOK {
			httpapi.WriteError(w, http.StatusBadRequest)
			return
		}
		orderID = &v
	}

	raw, err := h.store.RedeemGiftCredit(r.Context(), RedeemGiftCreditParams{
		Subject:      subject,
		GiftCreditID: id,
		RequestKey:   reqID,
		AmountMinor:  amount,
		StoreID:      storeID,
		OrderID:      orderID,
	})
	if !writeGiftCreditCommandStatus(w, raw, err) {
		return
	}
	writeGiftCreditJSON(w, http.StatusOK, raw)
}

func (h *GiftCreditHandler) Cancel(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	if h.store == nil || h.requireLinkedSubject == nil {
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return
	}
	subject, ok := h.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	id, ok := parseGiftCreditPathID(r)
	if !ok {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptionalNullable(
		r.Body,
		4096,
		[]string{"requestId"},
		[]string{"reason"},
		[]string{"reason"},
	)
	if !ok {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	reqID, reqOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	if !reqOK || reqID == uuid.Nil {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}

	var reason *string
	if raw, present := fields["reason"]; present && raw != nil {
		s, sOK := raw.(string)
		if !sOK || !httpapi.ValidTextField(s, giftCreditMaxReason) {
			httpapi.WriteError(w, http.StatusBadRequest)
			return
		}
		trimmed := strings.TrimSpace(s)
		if trimmed != "" {
			reason = &trimmed
		}
	}

	raw, err := h.store.CancelGiftCredit(r.Context(), CancelGiftCreditParams{
		Subject:      subject,
		GiftCreditID: id,
		RequestKey:   reqID,
		Reason:       reason,
	})
	if !writeGiftCreditCommandStatus(w, raw, err) {
		return
	}
	writeGiftCreditJSON(w, http.StatusOK, raw)
}
