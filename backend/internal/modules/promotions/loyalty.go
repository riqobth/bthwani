package promotions

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"strconv"
	"strings"
	"time"
	"unicode"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/promotions/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const (
	loyaltyProgramPlatform = "platform"
	loyaltyProgramStore    = "store"

	fundingPartyPlatform = "platform"
	fundingPartyStore    = "store"
	fundingPartyShared   = "shared"

	budgetActionReserve = "reserve"
	budgetActionRelease = "release"

	maxLoyaltyBodyBytes = 16 << 10
	maxCampaignKeyLen   = 128
)

var (
	ErrLoyaltyInvalidInput = errors.New("promotions: invalid loyalty input")
	ErrLoyaltyForbidden    = errors.New("promotions: loyalty operation forbidden")
	ErrLoyaltyNotFound     = errors.New("promotions: loyalty resource not found")
	ErrLoyaltyConflict     = errors.New("promotions: loyalty conflict")
)

type LoyaltyAccount struct {
	ID            int64     `json:"id"`
	ProgramScope  string    `json:"programScope"`
	StoreID       *int64    `json:"storeId"`
	PersonID      int64     `json:"personId"`
	PointsBalance int64     `json:"pointsBalance"`
	Revision      int64     `json:"revision"`
	CreatedAt     time.Time `json:"createdAt"`
	UpdatedAt     time.Time `json:"updatedAt"`
}

type CampaignBudgetPool struct {
	CampaignKey      string    `json:"campaignKey"`
	FundingParty     string    `json:"fundingParty"`
	BudgetLimitMinor int64     `json:"budgetLimitMinor"`
	ReservedMinor    int64     `json:"reservedMinor"`
	Currency         string    `json:"currency"`
	Revision         int64     `json:"revision"`
	CreatedAt        time.Time `json:"createdAt"`
	UpdatedAt        time.Time `json:"updatedAt"`
}

type CampaignBudgetReservation struct {
	ID           int64     `json:"id"`
	RequestID    uuid.UUID `json:"requestId"`
	CampaignKey  string    `json:"campaignKey"`
	OrderID      int64     `json:"orderId"`
	Action       string    `json:"action"`
	AmountMinor  int64     `json:"amountMinor"`
	FundingParty string    `json:"fundingParty"`
	CreatedAt    time.Time `json:"createdAt"`
}

type CampaignBudgetResult struct {
	Pool        CampaignBudgetPool        `json:"pool"`
	Reservation CampaignBudgetReservation `json:"reservation"`
	Replayed    bool                      `json:"replayed"`
}

type ReserveCampaignBudgetInput struct {
	RequestID    uuid.UUID `json:"requestId"`
	CampaignKey  string    `json:"campaignKey"`
	OrderID      int64     `json:"orderId"`
	AmountMinor  int64     `json:"amountMinor"`
	FundingParty string    `json:"fundingParty"`
}

type ReleaseCampaignBudgetInput struct {
	RequestID    uuid.UUID `json:"requestId"`
	CampaignKey  string    `json:"campaignKey"`
	OrderID      int64     `json:"orderId"`
	AmountMinor  int64     `json:"amountMinor"`
	FundingParty string    `json:"fundingParty"`
}

// LoyaltyStore persists integer loyalty points and campaign budget reservations.
type LoyaltyStore interface {
	ReadOperatorLoyaltyAccount(ctx context.Context, subject uuid.UUID, programScope string, storeID *int64, personID int64) (LoyaltyAccount, error)
	ReadLoyaltyAccount(ctx context.Context, subject uuid.UUID, programScope string, storeID, personID *int64) (LoyaltyAccount, error)
	ReserveCampaignBudget(ctx context.Context, in ReserveCampaignBudgetInput) (CampaignBudgetResult, error)
	ReleaseCampaignBudget(ctx context.Context, in ReleaseCampaignBudgetInput) (CampaignBudgetResult, error)
}

// LoyaltyHandler serves the loyalty points and campaign budget endpoints.
type LoyaltyHandler struct {
	store                LoyaltyStore
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	requireOperator      func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func NewLoyaltyHandler(
	store LoyaltyStore,
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool),
	requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool),
) *LoyaltyHandler {
	return &LoyaltyHandler{
		store:                store,
		requireLinkedSubject: requireLinkedSubject,
		requireOperator:      requireOperator,
	}
}

type sqlLoyaltyStore struct {
	queries *queries.Queries
}

func loyaltyOptInt8(v *int64) pgtype.Int8 {
	if v == nil {
		return pgtype.Int8{}
	}
	return pgtype.Int8{Int64: *v, Valid: true}
}

func decodeLoyaltyPGError(err error) error {
	if err == nil {
		return nil
	}
	switch httpapi.PGCode(err) {
	case "22023", "23514":
		return ErrLoyaltyInvalidInput
	case "42501":
		return ErrLoyaltyForbidden
	case "P0002":
		return ErrLoyaltyNotFound
	case "23505", "40001", "PT409", "BS002":
		return ErrLoyaltyConflict
	default:
		return err
	}
}

func (s sqlLoyaltyStore) ReadOperatorLoyaltyAccount(ctx context.Context, subject uuid.UUID, programScope string, storeID *int64, personID int64) (LoyaltyAccount, error) {
	raw, err := s.queries.ReadOperatorLoyaltyAccount(ctx, queries.ReadOperatorLoyaltyAccountParams{
		Subject:      pgtype.UUID{Bytes: subject, Valid: true},
		ProgramScope: programScope,
		StoreID:      loyaltyOptInt8(storeID),
		PersonID:     personID,
	})
	if err != nil {
		return LoyaltyAccount{}, decodeLoyaltyPGError(err)
	}
	var account LoyaltyAccount
	if err := json.Unmarshal(raw, &account); err != nil {
		return LoyaltyAccount{}, err
	}
	return account, nil
}

func (s sqlLoyaltyStore) ReadLoyaltyAccount(ctx context.Context, subject uuid.UUID, programScope string, storeID, personID *int64) (LoyaltyAccount, error) {
	raw, err := s.queries.ReadLoyaltyAccount(ctx, queries.ReadLoyaltyAccountParams{
		Subject:      pgtype.UUID{Bytes: subject, Valid: true},
		ProgramScope: programScope,
		StoreID:      loyaltyOptInt8(storeID),
		PersonID:     loyaltyOptInt8(personID),
	})
	if err != nil {
		return LoyaltyAccount{}, decodeLoyaltyPGError(err)
	}
	var out LoyaltyAccount
	if err := json.Unmarshal(raw, &out); err != nil {
		return LoyaltyAccount{}, err
	}
	return out, nil
}

func (s sqlLoyaltyStore) ReserveCampaignBudget(ctx context.Context, in ReserveCampaignBudgetInput) (CampaignBudgetResult, error) {
	raw, err := s.queries.ReserveCampaignBudget(ctx, queries.ReserveCampaignBudgetParams{
		RequestID:    pgtype.UUID{Bytes: in.RequestID, Valid: true},
		CampaignKey:  in.CampaignKey,
		OrderID:      in.OrderID,
		AmountMinor:  in.AmountMinor,
		FundingParty: in.FundingParty,
	})
	if err != nil {
		return CampaignBudgetResult{}, decodeLoyaltyPGError(err)
	}
	var out CampaignBudgetResult
	if err := json.Unmarshal(raw, &out); err != nil {
		return CampaignBudgetResult{}, err
	}
	return out, nil
}

func (s sqlLoyaltyStore) ReleaseCampaignBudget(ctx context.Context, in ReleaseCampaignBudgetInput) (CampaignBudgetResult, error) {
	raw, err := s.queries.ReleaseCampaignBudget(ctx, queries.ReleaseCampaignBudgetParams{
		RequestID:    pgtype.UUID{Bytes: in.RequestID, Valid: true},
		CampaignKey:  in.CampaignKey,
		OrderID:      in.OrderID,
		AmountMinor:  in.AmountMinor,
		FundingParty: in.FundingParty,
	})
	if err != nil {
		return CampaignBudgetResult{}, decodeLoyaltyPGError(err)
	}
	var out CampaignBudgetResult
	if err := json.Unmarshal(raw, &out); err != nil {
		return CampaignBudgetResult{}, err
	}
	return out, nil
}

func (p *Promotions) RegisterLoyaltyRoutes(mux *http.ServeMux) {
	if p == nil || mux == nil {
		return
	}
	var store LoyaltyStore
	if p.queries != nil {
		store = sqlLoyaltyStore{queries: p.queries}
	}
	NewLoyaltyHandler(store, p.requireLinkedSubject, p.requireOperator).RegisterRoutes(mux)
}

// LoyaltyHandler returns the wired handler for OpenAPI ServerInterface delegation.
func (p *Promotions) LoyaltyHandler() *LoyaltyHandler {
	var store LoyaltyStore
	if p.queries != nil {
		store = sqlLoyaltyStore{queries: p.queries}
	}
	return NewLoyaltyHandler(store, p.requireLinkedSubject, p.requireOperator)
}

func (h *LoyaltyHandler) RegisterRoutes(mux *http.ServeMux) {
	if h == nil || mux == nil {
		return
	}
	mux.HandleFunc("GET /promotions/loyalty/account", h.GetLoyaltyAccount)
	mux.HandleFunc("GET /promotions/loyalty/operator-account", h.GetOperatorLoyaltyAccount)
	mux.HandleFunc("POST /promotions/campaigns/budget/reserve", h.ReserveCampaignBudget)
	mux.HandleFunc("POST /promotions/campaigns/budget/release", h.ReleaseCampaignBudget)
}

func writeLoyaltyError(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, ErrLoyaltyInvalidInput):
		httpapi.WriteError(w, http.StatusBadRequest)
	case errors.Is(err, ErrLoyaltyForbidden):
		httpapi.WriteError(w, http.StatusForbidden)
	case errors.Is(err, ErrLoyaltyNotFound):
		httpapi.WriteError(w, http.StatusNotFound)
	case errors.Is(err, ErrLoyaltyConflict):
		httpapi.WriteError(w, http.StatusConflict)
	default:
		switch httpapi.PGCode(err) {
		case "22023", "23514":
			httpapi.WriteError(w, http.StatusBadRequest)
		case "42501":
			httpapi.WriteError(w, http.StatusForbidden)
		case "23505", "40001":
			httpapi.WriteError(w, http.StatusConflict)
		default:
			httpapi.WriteError(w, http.StatusServiceUnavailable)
		}
	}
}

func (h *LoyaltyHandler) requireStore(w http.ResponseWriter) bool {
	w.Header().Set("Cache-Control", "no-store")
	if h.store == nil {
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return false
	}
	return true
}

func (h *LoyaltyHandler) requireSubject(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	w.Header().Set("Cache-Control", "no-store")
	if h.requireLinkedSubject == nil {
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return uuid.Nil, false
	}
	return h.requireLinkedSubject(w, r)
}

func (h *LoyaltyHandler) requireOp(w http.ResponseWriter, r *http.Request) bool {
	w.Header().Set("Cache-Control", "no-store")
	if h.requireOperator == nil {
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return false
	}
	_, ok := h.requireOperator(w, r)
	return ok
}

func validProgramScope(scope string, storeID *int64) bool {
	switch scope {
	case loyaltyProgramPlatform:
		return storeID == nil
	case loyaltyProgramStore:
		return storeID != nil && httpapi.ValidSafeID(*storeID)
	default:
		return false
	}
}

func validFundingParty(party string) bool {
	return party == fundingPartyPlatform || party == fundingPartyStore || party == fundingPartyShared
}

func validCampaignKey(key string) bool {
	if key == "" || key != strings.TrimSpace(key) || len([]rune(key)) > maxCampaignKeyLen {
		return false
	}
	for _, r := range key {
		if unicode.IsControl(r) {
			return false
		}
	}
	return true
}

func decodeLoyaltyJSON(w http.ResponseWriter, r *http.Request, required, optional []string) (map[string]any, bool) {
	if !httpapi.ValidJSONContentType(r) || r.Body == nil {
		httpapi.WriteError(w, http.StatusBadRequest)
		return nil, false
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, maxLoyaltyBodyBytes, required, optional)
	if !ok {
		httpapi.WriteError(w, http.StatusBadRequest)
		return nil, false
	}
	return fields, true
}

func parseOptionalPositiveID(fields map[string]any, name string) (*int64, bool) {
	raw, exists := fields[name]
	if !exists || raw == nil {
		return nil, true
	}
	id, ok := httpapi.ParseStrictInt64(raw, 1, 9007199254740991)
	if !ok {
		return nil, false
	}
	return &id, true
}

func parseBudgetFields(fields map[string]any) (uuid.UUID, string, int64, int64, string, bool) {
	reqID, ok := httpapi.ParseCanonicalUUID(fields["requestId"])
	if !ok {
		return uuid.Nil, "", 0, 0, "", false
	}
	campaignKey, ok := fields["campaignKey"].(string)
	if !ok || !validCampaignKey(campaignKey) {
		return uuid.Nil, "", 0, 0, "", false
	}
	orderID, ok := httpapi.ParseStrictInt64(fields["orderId"], 1, 9007199254740991)
	if !ok {
		return uuid.Nil, "", 0, 0, "", false
	}
	amountMinor, ok := httpapi.ParseStrictInt64(fields["amountMinor"], 1, 9007199254740991)
	if !ok {
		return uuid.Nil, "", 0, 0, "", false
	}
	fundingParty, ok := fields["fundingParty"].(string)
	if !ok || !validFundingParty(fundingParty) {
		return uuid.Nil, "", 0, 0, "", false
	}
	return reqID, campaignKey, orderID, amountMinor, fundingParty, true
}

func (h *LoyaltyHandler) GetOperatorLoyaltyAccount(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	if h.requireOperator == nil {
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return
	}
	subject, ok := h.requireOperator(w, r)
	if !ok || !h.requireStore(w) {
		return
	}
	q := r.URL.Query()
	scope := q.Get("programScope")
	personID, err := strconv.ParseInt(q.Get("personId"), 10, 64)
	if err != nil || !httpapi.ValidSafeID(personID) {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	var storeID *int64
	if raw := q.Get("storeId"); raw != "" {
		id, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || !httpapi.ValidSafeID(id) {
			httpapi.WriteError(w, http.StatusBadRequest)
			return
		}
		storeID = &id
	}
	if !validProgramScope(scope, storeID) {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	account, err := h.store.ReadOperatorLoyaltyAccount(r.Context(), subject, scope, storeID, personID)
	if err != nil {
		writeLoyaltyError(w, err)
		return
	}
	httpapi.WriteJSON(w, http.StatusOK, account)
}

func (h *LoyaltyHandler) GetLoyaltyAccount(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireSubject(w, r)
	if !ok || !h.requireStore(w) {
		return
	}
	q := r.URL.Query()
	scope := q.Get("programScope")
	var personID *int64
	if raw := q.Get("personId"); raw != "" {
		id, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || !httpapi.ValidSafeID(id) {
			httpapi.WriteError(w, http.StatusBadRequest)
			return
		}
		personID = &id
	}
	var storeID *int64
	if rawStore := q.Get("storeId"); rawStore != "" {
		id, err := strconv.ParseInt(rawStore, 10, 64)
		if err != nil || !httpapi.ValidSafeID(id) {
			httpapi.WriteError(w, http.StatusBadRequest)
			return
		}
		storeID = &id
	}
	if !validProgramScope(scope, storeID) {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	account, err := h.store.ReadLoyaltyAccount(r.Context(), subject, scope, storeID, personID)
	if err != nil {
		writeLoyaltyError(w, err)
		return
	}
	httpapi.WriteJSON(w, http.StatusOK, account)
}

func (h *LoyaltyHandler) ReserveCampaignBudget(w http.ResponseWriter, r *http.Request) {
	if !h.requireOp(w, r) || !h.requireStore(w) {
		return
	}
	fields, ok := decodeLoyaltyJSON(w, r,
		[]string{"requestId", "campaignKey", "orderId", "amountMinor", "fundingParty"},
		nil,
	)
	if !ok {
		return
	}
	reqID, campaignKey, orderID, amountMinor, fundingParty, ok := parseBudgetFields(fields)
	if !ok {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	result, err := h.store.ReserveCampaignBudget(r.Context(), ReserveCampaignBudgetInput{
		RequestID:    reqID,
		CampaignKey:  campaignKey,
		OrderID:      orderID,
		AmountMinor:  amountMinor,
		FundingParty: fundingParty,
	})
	if err != nil {
		writeLoyaltyError(w, err)
		return
	}
	status := http.StatusCreated
	if result.Replayed {
		status = http.StatusOK
	}
	httpapi.WriteJSON(w, status, result)
}

func (h *LoyaltyHandler) ReleaseCampaignBudget(w http.ResponseWriter, r *http.Request) {
	if !h.requireOp(w, r) || !h.requireStore(w) {
		return
	}
	fields, ok := decodeLoyaltyJSON(w, r,
		[]string{"requestId", "campaignKey", "orderId", "amountMinor", "fundingParty"},
		nil,
	)
	if !ok {
		return
	}
	reqID, campaignKey, orderID, amountMinor, fundingParty, ok := parseBudgetFields(fields)
	if !ok {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	result, err := h.store.ReleaseCampaignBudget(r.Context(), ReleaseCampaignBudgetInput{
		RequestID:    reqID,
		CampaignKey:  campaignKey,
		OrderID:      orderID,
		AmountMinor:  amountMinor,
		FundingParty: fundingParty,
	})
	if err != nil {
		writeLoyaltyError(w, err)
		return
	}
	httpapi.WriteJSON(w, http.StatusOK, result)
}

// Keep unused imports check clean in case callers inspect JSON round-tripping.
var _ = json.Marshal
