package promotions

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
)

type memoryLoyaltyStore struct {
	mu           sync.Mutex
	nextAcctID   int64
	nextResID    int64
	accounts     map[string]*LoyaltyAccount
	pools        map[string]*CampaignBudgetPool
	reservations map[uuid.UUID]CampaignBudgetReservation
	forceErr     error
}

func newMemoryLoyaltyStore() *memoryLoyaltyStore {
	return &memoryLoyaltyStore{
		nextAcctID:   1,
		nextResID:    1,
		accounts:     make(map[string]*LoyaltyAccount),
		pools:        make(map[string]*CampaignBudgetPool),
		reservations: make(map[uuid.UUID]CampaignBudgetReservation),
	}
}

func accountKey(scope string, storeID *int64, personID int64) string {
	var sid int64
	if storeID != nil {
		sid = *storeID
	}
	return fmt.Sprintf("%s:%d:%d", scope, sid, personID)
}

func (m *memoryLoyaltyStore) ReadOperatorLoyaltyAccount(ctx context.Context, subject uuid.UUID, scope string, storeID *int64, personID int64) (LoyaltyAccount, error) {
	return m.ReadLoyaltyAccount(ctx, subject, scope, storeID, &personID)
}

var testLoyaltySubject = uuid.MustParse("11111111-1111-4111-8111-111111111111")

func (m *memoryLoyaltyStore) ReadLoyaltyAccount(_ context.Context, subject uuid.UUID, scope string, storeID, personID *int64) (LoyaltyAccount, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.forceErr != nil {
		return LoyaltyAccount{}, m.forceErr
	}
	if subject != testLoyaltySubject || (personID != nil && *personID != 42) {
		return LoyaltyAccount{}, ErrLoyaltyForbidden
	}
	acct, ok := m.accounts[accountKey(scope, storeID, 42)]
	if !ok {
		return LoyaltyAccount{}, ErrLoyaltyNotFound
	}
	return *acct, nil
}

func (m *memoryLoyaltyStore) ReserveCampaignBudget(_ context.Context, in ReserveCampaignBudgetInput) (CampaignBudgetResult, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.forceErr != nil {
		return CampaignBudgetResult{}, m.forceErr
	}
	if existing, ok := m.reservations[in.RequestID]; ok {
		pool := m.pools[existing.CampaignKey]
		if existing.Action != budgetActionReserve || existing.CampaignKey != in.CampaignKey ||
			existing.OrderID != in.OrderID || existing.AmountMinor != in.AmountMinor ||
			existing.FundingParty != in.FundingParty {
			return CampaignBudgetResult{}, ErrLoyaltyConflict
		}
		return CampaignBudgetResult{Pool: *pool, Reservation: existing, Replayed: true}, nil
	}
	pool := m.pools[in.CampaignKey]
	if pool == nil {
		return CampaignBudgetResult{}, ErrLoyaltyNotFound
	}
	if pool.FundingParty != in.FundingParty {
		return CampaignBudgetResult{}, ErrLoyaltyInvalidInput
	}
	if pool.ReservedMinor+in.AmountMinor > pool.BudgetLimitMinor {
		return CampaignBudgetResult{}, ErrLoyaltyConflict
	}
	now := time.Now().UTC()
	res := CampaignBudgetReservation{
		ID:           m.nextResID,
		RequestID:    in.RequestID,
		CampaignKey:  in.CampaignKey,
		OrderID:      in.OrderID,
		Action:       budgetActionReserve,
		AmountMinor:  in.AmountMinor,
		FundingParty: in.FundingParty,
		CreatedAt:    now,
	}
	m.nextResID++
	m.reservations[in.RequestID] = res
	pool.ReservedMinor += in.AmountMinor
	pool.Revision++
	pool.UpdatedAt = now
	return CampaignBudgetResult{Pool: *pool, Reservation: res, Replayed: false}, nil
}

func (m *memoryLoyaltyStore) ReleaseCampaignBudget(_ context.Context, in ReleaseCampaignBudgetInput) (CampaignBudgetResult, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.forceErr != nil {
		return CampaignBudgetResult{}, m.forceErr
	}
	if existing, ok := m.reservations[in.RequestID]; ok {
		pool := m.pools[existing.CampaignKey]
		if existing.Action != budgetActionRelease || existing.CampaignKey != in.CampaignKey ||
			existing.OrderID != in.OrderID || existing.AmountMinor != in.AmountMinor ||
			existing.FundingParty != in.FundingParty {
			return CampaignBudgetResult{}, ErrLoyaltyConflict
		}
		return CampaignBudgetResult{Pool: *pool, Reservation: existing, Replayed: true}, nil
	}
	pool := m.pools[in.CampaignKey]
	if pool == nil {
		return CampaignBudgetResult{}, ErrLoyaltyNotFound
	}
	if pool.FundingParty != in.FundingParty {
		return CampaignBudgetResult{}, ErrLoyaltyInvalidInput
	}
	if pool.ReservedMinor < in.AmountMinor {
		return CampaignBudgetResult{}, ErrLoyaltyConflict
	}
	now := time.Now().UTC()
	res := CampaignBudgetReservation{
		ID:           m.nextResID,
		RequestID:    in.RequestID,
		CampaignKey:  in.CampaignKey,
		OrderID:      in.OrderID,
		Action:       budgetActionRelease,
		AmountMinor:  in.AmountMinor,
		FundingParty: in.FundingParty,
		CreatedAt:    now,
	}
	m.nextResID++
	m.reservations[in.RequestID] = res
	pool.ReservedMinor -= in.AmountMinor
	pool.Revision++
	pool.UpdatedAt = now
	return CampaignBudgetResult{Pool: *pool, Reservation: res, Replayed: false}, nil
}

func newTestLoyaltyMux(store LoyaltyStore) *http.ServeMux {
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return testLoyaltySubject, true
	}
	mux := http.NewServeMux()
	NewLoyaltyHandler(store, allow, allow).RegisterRoutes(mux)
	return mux
}

func postJSON(mux *http.ServeMux, path string, body any) *httptest.ResponseRecorder {
	raw, _ := json.Marshal(body)
	req := httptest.NewRequest(http.MethodPost, path, bytes.NewReader(raw))
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	return rec
}

func TestCustomerAuthorizationDoesNotPermitLoyaltyAdjustments(t *testing.T) {
	mux := http.NewServeMux()
	linked := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return testLoyaltySubject, true
	}
	operator := func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
		w.WriteHeader(http.StatusForbidden)
		return uuid.Nil, false
	}
	NewLoyaltyHandler(newMemoryLoyaltyStore(), linked, operator).RegisterRoutes(mux)

	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/promotions/loyalty/operator-account?programScope=platform&personId=42", nil))
	if rec.Code != http.StatusForbidden {
		t.Fatalf("Operator lookup status = %d, want 403", rec.Code)
	}
	for _, route := range []string{"/promotions/loyalty/earn", "/promotions/loyalty/reverse"} {
		if rec := postJSON(mux, route, map[string]any{}); rec.Code != http.StatusNotFound {
			t.Errorf("%s status = %d, want 404", route, rec.Code)
		}
	}
}

func TestLoyaltyValidationAndErrorMapping(t *testing.T) {
	store := newMemoryLoyaltyStore()
	mux := newTestLoyaltyMux(store)

	if rec := postJSON(mux, "/promotions/loyalty/redeem", map[string]any{}); rec.Code != http.StatusNotFound {
		t.Fatalf("obsolete redeem route status = %d, want 404", rec.Code)
	}

	// Missing account returns 404.
	getReq := httptest.NewRequest(http.MethodGet, "/promotions/loyalty/account?programScope=platform", nil)
	getRec := httptest.NewRecorder()
	mux.ServeHTTP(getRec, getReq)
	if getRec.Code != http.StatusNotFound {
		t.Fatalf("missing account status = %d, want 404", getRec.Code)
	}

	// Forbidden error mapping.
	store.forceErr = ErrLoyaltyForbidden
	getRec = httptest.NewRecorder()
	mux.ServeHTTP(getRec, httptest.NewRequest(http.MethodGet, "/promotions/loyalty/account?programScope=platform&personId=10", nil))
	if getRec.Code != http.StatusForbidden {
		t.Fatalf("forbidden status = %d, want 403", getRec.Code)
	}

	// Unconfigured Promotions.RegisterLoyaltyRoutes returns 503.
	p := &Promotions{}
	unwiredMux := http.NewServeMux()
	p.RegisterLoyaltyRoutes(unwiredMux)
	rec := httptest.NewRecorder()
	unwiredMux.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/promotions/loyalty/account?programScope=platform&personId=10", nil))
	if rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("unwired status = %d, want 503", rec.Code)
	}
	if rec.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("expected Cache-Control: no-store on 503")
	}
}

func TestCampaignBudgetConcurrentReserveNoOverrunAndRelease(t *testing.T) {
	store := newMemoryLoyaltyStore()
	now := time.Now().UTC()
	store.pools["ramadan-2026"] = &CampaignBudgetPool{
		CampaignKey:      "ramadan-2026",
		FundingParty:     "shared",
		BudgetLimitMinor: 1000,
		ReservedMinor:    0,
		Currency:         "YER",
		Revision:         1,
		CreatedAt:        now,
		UpdatedAt:        now,
	}
	mux := newTestLoyaltyMux(store)

	const workers = 10
	const amount = 250 // Only 4 can succeed (4 * 250 = 1000).
	codes := make(chan int, workers)
	var wg sync.WaitGroup
	for i := 0; i < workers; i++ {
		wg.Add(1)
		go func(orderID int) {
			defer wg.Done()
			rec := postJSON(mux, "/promotions/campaigns/budget/reserve", map[string]any{
				"requestId":    uuid.New().String(),
				"campaignKey":  "ramadan-2026",
				"orderId":      orderID + 1,
				"amountMinor":  amount,
				"fundingParty": "shared",
			})
			codes <- rec.Code
		}(i)
	}
	wg.Wait()
	close(codes)

	created := 0
	conflicts := 0
	for code := range codes {
		switch code {
		case http.StatusCreated:
			created++
		case http.StatusConflict:
			conflicts++
		default:
			t.Fatalf("unexpected status %d during concurrent reserve", code)
		}
	}
	if created != 4 || conflicts != 6 {
		t.Fatalf("created=%d conflicts=%d, want 4 and 6", created, conflicts)
	}
	if store.pools["ramadan-2026"].ReservedMinor != 1000 {
		t.Fatalf("reservedMinor = %d, want 1000", store.pools["ramadan-2026"].ReservedMinor)
	}

	// Release one cancelled order's exact share -> reserved drops to 750.
	rec := postJSON(mux, "/promotions/campaigns/budget/release", map[string]any{
		"requestId":    uuid.New().String(),
		"campaignKey":  "ramadan-2026",
		"orderId":      1,
		"amountMinor":  amount,
		"fundingParty": "shared",
	})
	if rec.Code != http.StatusOK {
		t.Fatalf("release status = %d, want 200", rec.Code)
	}
	if store.pools["ramadan-2026"].ReservedMinor != 750 {
		t.Fatalf("reservedMinor after release = %d, want 750", store.pools["ramadan-2026"].ReservedMinor)
	}

	// Mismatched fundingParty rejected with 400.
	rec = postJSON(mux, "/promotions/campaigns/budget/reserve", map[string]any{
		"requestId":    uuid.New().String(),
		"campaignKey":  "ramadan-2026",
		"orderId":      99,
		"amountMinor":  100,
		"fundingParty": "platform",
	})
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("mismatched fundingParty status = %d, want 400", rec.Code)
	}
}
