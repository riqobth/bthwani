package finance

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"

	"github.com/google/uuid"
)

type fakeGiftCreditRecord struct {
	ID                int64     `json:"id"`
	RequestID         uuid.UUID `json:"requestId"`
	PayerSubject      uuid.UUID `json:"-"`
	RecipientPersonID *int64    `json:"recipientPersonId"`
	RecipientVerified bool      `json:"recipientVerified"`
	AmountMinor       int64     `json:"amountMinor"`
	RemainingMinor    int64     `json:"remainingMinor"`
	DiscountMinor     int64     `json:"discountMinor"`
	Currency          string    `json:"currency"`
	NoAutoExpiry      bool      `json:"noAutoExpiry"`
	EligibleStoreIDs  []int64   `json:"eligibleStoreIds"`
	PayerDebited      bool      `json:"payerDebited"`
	State             string    `json:"state"`
	Revision          int64     `json:"revision"`
}

type fakeGiftCreditStore struct {
	mu       sync.Mutex
	nextID   int64
	byID     map[int64]*fakeGiftCreditRecord
	byReq    map[uuid.UUID]int64
	redeemed map[uuid.UUID]bool
	forceErr error
	forceRaw []byte
}

func newFakeGiftCreditStore() *fakeGiftCreditStore {
	return &fakeGiftCreditStore{
		nextID:   1,
		byID:     make(map[int64]*fakeGiftCreditRecord),
		byReq:    make(map[uuid.UUID]int64),
		redeemed: make(map[uuid.UUID]bool),
	}
}

func (s *fakeGiftCreditStore) marshal(rec *fakeGiftCreditRecord) ([]byte, error) {
	return json.Marshal(rec)
}

func (s *fakeGiftCreditStore) IssueGiftCredit(_ context.Context, p IssueGiftCreditParams) ([]byte, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.forceErr != nil {
		return nil, s.forceErr
	}
	if s.forceRaw != nil {
		return s.forceRaw, nil
	}
	if p.DiscountMinor != 0 {
		return []byte("400"), nil
	}
	if id, ok := s.byReq[p.RequestKey]; ok {
		return s.marshal(s.byID[id])
	}
	rec := &fakeGiftCreditRecord{
		ID:                s.nextID,
		RequestID:         p.RequestKey,
		PayerSubject:      p.Subject,
		RecipientPersonID: p.RecipientPersonID,
		AmountMinor:       p.AmountMinor,
		RemainingMinor:    p.AmountMinor,
		DiscountMinor:     0,
		Currency:          p.Currency,
		NoAutoExpiry:      true,
		EligibleStoreIDs:  p.EligibleStoreIDs,
		State:             "pending_recipient_verification",
		Revision:          1,
	}
	s.byID[rec.ID] = rec
	s.byReq[p.RequestKey] = rec.ID
	s.nextID++
	return s.marshal(rec)
}

func (s *fakeGiftCreditStore) VerifyGiftCreditRecipient(_ context.Context, p VerifyGiftCreditRecipientParams) ([]byte, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.forceErr != nil {
		return nil, s.forceErr
	}
	rec, ok := s.byID[p.GiftCreditID]
	if !ok {
		return []byte("404"), nil
	}
	if rec.State != "pending_recipient_verification" {
		return []byte("409"), nil
	}
	rid := p.RecipientPersonID
	rec.RecipientPersonID = &rid
	rec.RecipientVerified = true
	rec.PayerDebited = true
	rec.State = "active"
	rec.Revision++
	return s.marshal(rec)
}

func (s *fakeGiftCreditStore) RedeemGiftCredit(_ context.Context, p RedeemGiftCreditParams) ([]byte, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.forceErr != nil {
		return nil, s.forceErr
	}
	rec, ok := s.byID[p.GiftCreditID]
	if !ok {
		return []byte("404"), nil
	}
	if s.redeemed[p.RequestKey] {
		return s.marshal(rec)
	}
	if rec.State != "active" && rec.State != "partially_redeemed" {
		return []byte("409"), nil
	}
	if len(rec.EligibleStoreIDs) > 0 {
		if p.StoreID == nil {
			return []byte("409"), nil
		}
		allowed := false
		for _, sid := range rec.EligibleStoreIDs {
			if sid == *p.StoreID {
				allowed = true
				break
			}
		}
		if !allowed {
			return []byte("409"), nil
		}
	}
	if p.AmountMinor > rec.RemainingMinor {
		return []byte("409"), nil
	}
	rec.RemainingMinor -= p.AmountMinor
	if rec.RemainingMinor == 0 {
		rec.State = "fully_redeemed"
	} else {
		rec.State = "partially_redeemed"
	}
	rec.Revision++
	s.redeemed[p.RequestKey] = true
	return s.marshal(rec)
}

func (s *fakeGiftCreditStore) CancelGiftCredit(_ context.Context, p CancelGiftCreditParams) ([]byte, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.forceErr != nil {
		return nil, s.forceErr
	}
	rec, ok := s.byID[p.GiftCreditID]
	if !ok {
		return []byte("404"), nil
	}
	if rec.State == "cancelled" || rec.State == "exceptional_review" || rec.State == "fully_redeemed" {
		return []byte("409"), nil
	}
	if rec.RemainingMinor == rec.AmountMinor {
		rec.RemainingMinor = 0
		rec.PayerDebited = false
		rec.State = "cancelled"
	} else {
		rec.State = "exceptional_review"
	}
	rec.Revision++
	return s.marshal(rec)
}

func (s *fakeGiftCreditStore) ReadGiftCredit(_ context.Context, p ReadGiftCreditParams) ([]byte, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.forceErr != nil {
		return nil, s.forceErr
	}
	if s.forceRaw != nil {
		return s.forceRaw, nil
	}
	rec, ok := s.byID[p.GiftCreditID]
	if !ok {
		return []byte("404"), nil
	}
	return s.marshal(rec)
}

func newTestGiftCreditMux(store GiftCreditStore, subject uuid.UUID) *http.ServeMux {
	mux := http.NewServeMux()
	h := NewGiftCreditHandler(store, func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return subject, true
	})
	h.RegisterRoutes(mux)
	return mux
}

func doGiftCreditJSON(t *testing.T, mux *http.ServeMux, method, path string, body any) *httptest.ResponseRecorder {
	t.Helper()
	var buf bytes.Buffer
	if body != nil {
		if err := json.NewEncoder(&buf).Encode(body); err != nil {
			t.Fatalf("encode body: %v", err)
		}
	}
	req := httptest.NewRequest(method, path, &buf)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	rr := httptest.NewRecorder()
	mux.ServeHTTP(rr, req)
	return rr
}

func TestGiftCreditLifecycleAndDecisions(t *testing.T) {
	store := newFakeGiftCreditStore()
	subject := uuid.New()
	mux := newTestGiftCreditMux(store, subject)

	// Decision #135: reject non-zero discount on purchase.
	rr := doGiftCreditJSON(t, mux, http.MethodPost, "/finance/gift-credits", map[string]any{
		"requestId":     uuid.NewString(),
		"amountMinor":   5000,
		"discountMinor": 100,
		"currency":      "YER",
	})
	if rr.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for discountMinor>0, got %d", rr.Code)
	}
	if rr.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("expected Cache-Control: no-store")
	}

	// Decision #140: unverified recipient stays pending without payer debit.
	issueReqID := uuid.NewString()
	rr = doGiftCreditJSON(t, mux, http.MethodPost, "/finance/gift-credits", map[string]any{
		"recipientVerified": false,
		"requestId":         issueReqID,
		"amountMinor":       5000,
		"currency":          "YER",
		"eligibleStoreIds":  []int64{10, 20},
	})
	if rr.Code != http.StatusCreated {
		t.Fatalf("expected 201 for pending issue, got %d: %s", rr.Code, rr.Body.String())
	}
	var created fakeGiftCreditRecord
	if err := json.Unmarshal(rr.Body.Bytes(), &created); err != nil {
		t.Fatalf("unmarshal created: %v", err)
	}
	if created.State != "pending_recipient_verification" || created.PayerDebited || !created.NoAutoExpiry {
		t.Fatalf("unexpected pending record: %+v", created)
	}

	// Verify recipient transitions to active and marks payer debited.
	rr = doGiftCreditJSON(t, mux, http.MethodPost, "/finance/gift-credits/1/verify-recipient", map[string]any{
		"requestId":         uuid.NewString(),
		"recipientPersonId": 42,
	})
	if rr.Code != http.StatusOK {
		t.Fatalf("expected 200 for verify-recipient, got %d: %s", rr.Code, rr.Body.String())
	}
	var verified fakeGiftCreditRecord
	if err := json.Unmarshal(rr.Body.Bytes(), &verified); err != nil {
		t.Fatalf("unmarshal verified: %v", err)
	}
	if verified.State != "active" || !verified.RecipientVerified || !verified.PayerDebited {
		t.Fatalf("unexpected verified record: %+v", verified)
	}

	// Reject ineligible store redemption.
	rr = doGiftCreditJSON(t, mux, http.MethodPost, "/finance/gift-credits/1/redeem", map[string]any{
		"requestId":   uuid.NewString(),
		"amountMinor": 1000,
		"storeId":     99,
	})
	if rr.Code != http.StatusConflict {
		t.Fatalf("expected 409 for ineligible store, got %d", rr.Code)
	}

	// Partial redeem against eligible store succeeds.
	rr = doGiftCreditJSON(t, mux, http.MethodPost, "/finance/gift-credits/1/redeem", map[string]any{
		"requestId":   uuid.NewString(),
		"amountMinor": 1500,
		"storeId":     10,
		"orderId":     500,
	})
	if rr.Code != http.StatusOK {
		t.Fatalf("expected 200 for partial redeem, got %d: %s", rr.Code, rr.Body.String())
	}
	var partial fakeGiftCreditRecord
	if err := json.Unmarshal(rr.Body.Bytes(), &partial); err != nil {
		t.Fatalf("unmarshal partial: %v", err)
	}
	if partial.State != "partially_redeemed" || partial.RemainingMinor != 3500 {
		t.Fatalf("unexpected partial record: %+v", partial)
	}

	// Decision #159: cancelling partially redeemed credit enters exceptional_review.
	rr = doGiftCreditJSON(t, mux, http.MethodPost, "/finance/gift-credits/1/cancel", map[string]any{
		"requestId": uuid.NewString(),
		"reason":    "customer requested cancellation",
	})
	if rr.Code != http.StatusOK {
		t.Fatalf("expected 200 for cancel partial, got %d: %s", rr.Code, rr.Body.String())
	}
	var review fakeGiftCreditRecord
	if err := json.Unmarshal(rr.Body.Bytes(), &review); err != nil {
		t.Fatalf("unmarshal review: %v", err)
	}
	if review.State != "exceptional_review" || review.RemainingMinor != 3500 {
		t.Fatalf("unexpected review record: %+v", review)
	}

	// Unused gift credit cancellation sets cancelled with zero remaining.
	rr = doGiftCreditJSON(t, mux, http.MethodPost, "/finance/gift-credits", map[string]any{
		"requestId":         uuid.NewString(),
		"amountMinor":       2000,
		"currency":          "YER",
		"recipientPersonId": 42,
	})
	if rr.Code != http.StatusCreated {
		t.Fatalf("expected 201 for unused issue, got %d", rr.Code)
	}
	if err := json.Unmarshal(rr.Body.Bytes(), &created); err != nil {
		t.Fatalf("unmarshal preselected gift: %v", err)
	}
	if created.State != "pending_recipient_verification" || created.PayerDebited || created.RecipientVerified ||
		created.RecipientPersonID == nil || *created.RecipientPersonID != 42 {
		t.Fatalf("preselection must preserve an unfunded gift: %+v", created)
	}
	rr = doGiftCreditJSON(t, mux, http.MethodPost, "/finance/gift-credits/2/verify-recipient", map[string]any{
		"requestId":         uuid.NewString(),
		"recipientPersonId": 42,
	})
	if rr.Code != http.StatusOK {
		t.Fatalf("expected 200 for unused gift confirmation, got %d", rr.Code)
	}
	rr = doGiftCreditJSON(t, mux, http.MethodPost, "/finance/gift-credits/2/cancel", map[string]any{
		"requestId": uuid.NewString(),
	})
	if rr.Code != http.StatusOK {
		t.Fatalf("expected 200 for unused cancel, got %d", rr.Code)
	}
	var cancelled fakeGiftCreditRecord
	if err := json.Unmarshal(rr.Body.Bytes(), &cancelled); err != nil {
		t.Fatalf("unmarshal cancelled: %v", err)
	}
	if cancelled.State != "cancelled" || cancelled.RemainingMinor != 0 || cancelled.PayerDebited {
		t.Fatalf("unexpected cancelled record: %+v", cancelled)
	}
}

func TestGiftCreditStatusMappingAndValidation(t *testing.T) {
	store := newFakeGiftCreditStore()
	mux := newTestGiftCreditMux(store, uuid.New())

	// Only the old Customer build's literal false is accepted as a no-op.
	for _, legacyValue := range []any{true, "false", nil} {
		rr := doGiftCreditJSON(t, mux, http.MethodPost, "/finance/gift-credits", map[string]any{
			"requestId":         uuid.NewString(),
			"amountMinor":       1000,
			"currency":          "YER",
			"recipientVerified": legacyValue,
		})
		if rr.Code != http.StatusBadRequest || len(store.byID) != 0 {
			t.Fatalf("unsupported compatibility value %v reached issuance: %d", legacyValue, rr.Code)
		}
	}

	// Invalid path ID.
	rr := doGiftCreditJSON(t, mux, http.MethodGet, "/finance/gift-credits/0", nil)
	if rr.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for id=0, got %d", rr.Code)
	}

	// 403 mapping.
	store.forceRaw = []byte("403")
	rr = doGiftCreditJSON(t, mux, http.MethodGet, "/finance/gift-credits/1", nil)
	if rr.Code != http.StatusForbidden {
		t.Fatalf("expected 403, got %d", rr.Code)
	}

	// 404 mapping.
	store.forceRaw = []byte("404")
	rr = doGiftCreditJSON(t, mux, http.MethodGet, "/finance/gift-credits/1", nil)
	if rr.Code != http.StatusNotFound {
		t.Fatalf("expected 404, got %d", rr.Code)
	}

	// 503 mapping on store error.
	store.forceRaw = nil
	store.forceErr = errors.New("db down")
	rr = doGiftCreditJSON(t, mux, http.MethodGet, "/finance/gift-credits/1", nil)
	if rr.Code != http.StatusServiceUnavailable {
		t.Fatalf("expected 503, got %d", rr.Code)
	}
}

func TestGiftCreditConcurrentRedeemFencing(t *testing.T) {
	store := newFakeGiftCreditStore()
	mux := newTestGiftCreditMux(store, uuid.New())

	rr := doGiftCreditJSON(t, mux, http.MethodPost, "/finance/gift-credits", map[string]any{
		"requestId":         uuid.NewString(),
		"amountMinor":       1000,
		"currency":          "YER",
		"recipientPersonId": 42,
	})
	if rr.Code != http.StatusCreated {
		t.Fatalf("expected 201, got %d", rr.Code)
	}
	rr = doGiftCreditJSON(t, mux, http.MethodPost, "/finance/gift-credits/1/verify-recipient", map[string]any{
		"requestId":         uuid.NewString(),
		"recipientPersonId": 42,
	})
	if rr.Code != http.StatusOK {
		t.Fatalf("expected 200 for confirmation, got %d", rr.Code)
	}

	var wg sync.WaitGroup
	codes := make(chan int, 2)
	for i := 0; i < 2; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			res := doGiftCreditJSON(t, mux, http.MethodPost, "/finance/gift-credits/1/redeem", map[string]any{
				"requestId":   uuid.NewString(),
				"amountMinor": 1000,
			})
			codes <- res.Code
		}()
	}
	wg.Wait()
	close(codes)

	var okCount, conflictCount int
	for c := range codes {
		switch c {
		case http.StatusOK:
			okCount++
		case http.StatusConflict:
			conflictCount++
		default:
			t.Fatalf("unexpected status %d", c)
		}
	}
	if okCount != 1 || conflictCount != 1 {
		t.Fatalf("expected 1x200 and 1x409, got ok=%d conflict=%d", okCount, conflictCount)
	}
}

func TestGiftCreditFenceHeader(t *testing.T) {
	for _, tc := range []struct {
		raw    string
		err    error
		fenced bool
	}{
		{"400", nil, true}, {"403", nil, true}, {"404", nil, true},
		{"409", nil, true}, {"503", nil, false}, {"{}", nil, false},
		{"409", errors.New("database unavailable"), false},
	} {
		w := httptest.NewRecorder()
		writeGiftCreditCommandStatus(w, []byte(tc.raw), tc.err)
		if got := w.Header().Get("X-Gift-Request-Fenced") == "true"; got != tc.fenced {
			t.Errorf("raw %s error %v: fenced = %v", tc.raw, tc.err, got)
		}
	}
}
