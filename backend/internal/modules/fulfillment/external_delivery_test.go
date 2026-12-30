package fulfillment

import (
	"context"
	"encoding/json"
	"errors"
	"math"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type memExternalDeliveryStore struct {
	mu      sync.Mutex
	nextID  int64
	byID    map[int64]ExternalDeliveryRecord
	byReqID map[uuid.UUID]int64
	err     error
}

func newMemExternalDeliveryStore() *memExternalDeliveryStore {
	return &memExternalDeliveryStore{
		nextID:  1,
		byID:    make(map[int64]ExternalDeliveryRecord),
		byReqID: make(map[uuid.UUID]int64),
	}
}

func (m *memExternalDeliveryStore) QuoteExternalDelivery(_ context.Context, _ uuid.UUID, storeID int64, input ExternalDeliveryQuoteInput) ([]byte, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.err != nil {
		return nil, m.err
	}
	if existingID, ok := m.byReqID[input.RequestID]; ok {
		existing := m.byID[existingID]
		if existing.StoreID != storeID ||
			existing.PickupCity != input.PickupCity ||
			existing.PickupAddress != input.PickupAddress ||
			existing.RecipientName != input.RecipientName ||
			existing.RecipientPhone != input.RecipientPhone ||
			existing.DropoffAddress != input.DropoffAddress ||
			existing.DistanceMeters != input.DistanceMeters ||
			existing.Currency != input.Currency {
			return []byte("409"), nil
		}
		return json.Marshal(existing)
	}
	now := time.Now().UTC()
	fee := int64(500) + int64(math.Ceil(float64(input.DistanceMeters)/1000.0))*100
	storeName := input.PickupStoreName
	if storeName == "" {
		storeName = "Default Store"
	}
	rec := ExternalDeliveryRecord{
		ID:              m.nextID,
		RequestID:       input.RequestID,
		StoreID:         storeID,
		MerchantPersonID: 10,
		PickupStoreName: storeName,
		PickupCity:      input.PickupCity,
		PickupAddress:   input.PickupAddress,
		RecipientName:   input.RecipientName,
		RecipientPhone:  input.RecipientPhone,
		DropoffAddress:  input.DropoffAddress,
		DropoffLat:      input.DropoffLat,
		DropoffLng:      input.DropoffLng,
		DistanceMeters:  input.DistanceMeters,
		QuotedFeeMinor:  fee,
		Currency:        input.Currency,
		State:           "quoted",
		Revision:        1,
		CreatedAt:       now,
		UpdatedAt:       now,
	}
	m.byID[rec.ID] = rec
	m.byReqID[rec.RequestID] = rec.ID
	m.nextID++
	return json.Marshal(rec)
}

func (m *memExternalDeliveryStore) ReadExternalDelivery(_ context.Context, _ uuid.UUID, storeID, id int64) ([]byte, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.err != nil {
		return nil, m.err
	}
	rec, ok := m.byID[id]
	if !ok || rec.StoreID != storeID {
		return []byte("404"), nil
	}
	return json.Marshal(rec)
}

func (m *memExternalDeliveryStore) ConfirmExternalDelivery(_ context.Context, _ uuid.UUID, storeID, id, expectedRevision int64, consentConfirmed bool) ([]byte, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.err != nil {
		return nil, m.err
	}
	if !consentConfirmed {
		return []byte("400"), nil
	}
	rec, ok := m.byID[id]
	if !ok || rec.StoreID != storeID {
		return []byte("404"), nil
	}
	if rec.Revision != expectedRevision || rec.State != "quoted" {
		return []byte("409"), nil
	}
	now := time.Now().UTC()
	rec.State = "confirmed"
	rec.ConsentConfirmed = true
	rec.ConsentConfirmedAt = &now
	rec.Revision++
	rec.UpdatedAt = now
	m.byID[id] = rec
	return json.Marshal(rec)
}

func (m *memExternalDeliveryStore) CancelExternalDelivery(_ context.Context, _ uuid.UUID, storeID, id, expectedRevision int64, reason *string) ([]byte, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.err != nil {
		return nil, m.err
	}
	rec, ok := m.byID[id]
	if !ok || rec.StoreID != storeID {
		return []byte("404"), nil
	}
	if rec.Revision != expectedRevision || (rec.State != "quoted" && rec.State != "confirmed") {
		return []byte("409"), nil
	}
	now := time.Now().UTC()
	rec.State = "cancelled"
	rec.CancelReason = reason
	rec.Revision++
	rec.UpdatedAt = now
	m.byID[id] = rec
	return json.Marshal(rec)
}

func newTestExternalDeliveryMux(store ExternalDeliveryStore, ownerStoreID int64) (*http.ServeMux, uuid.UUID) {
	sub := uuid.MustParse("11111111-1111-4111-8111-111111111111")
	linkedSubject := func(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
		if r.Header.Get("X-Unauth") == "1" {
			httpapi.WriteError(w, 401)
			return uuid.Nil, false
		}
		return sub, true
	}
	ownsStore := func(_ context.Context, _ uuid.UUID, sID int64) (bool, error) {
		return sID == ownerStoreID, nil
	}
	h := NewExternalDeliveryHandler(store, linkedSubject, ownsStore)
	mux := http.NewServeMux()
	h.RegisterRoutes(mux)
	return mux, sub
}

func doJSONReq(mux *http.ServeMux, method, path, body string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, path, strings.NewReader(body))
	if body != "" {
		req.Header.Set("Content-Type", "application/json")
	}
	w := httptest.NewRecorder()
	mux.ServeHTTP(w, req)
	return w
}

func TestExternalDeliveryLifecycleAndInvariants(t *testing.T) {
	store := newMemExternalDeliveryStore()
	mux, _ := newTestExternalDeliveryMux(store, 42)

	quoteBody := `{
		"requestId": "22222222-2222-4222-8222-222222222222",
		"pickupStoreName": "متجر الأمل",
		"pickupCity": "صنعاء",
		"pickupAddress": "شارع الزبيري",
		"recipientName": "أحمد محمد",
		"recipientPhone": "+967771234567",
		"dropoffAddress": "شارع حدة",
		"dropoffLat": 15.35,
		"dropoffLng": 44.20,
		"distanceMeters": 3200,
		"currency": "YER"
	}`

	// 1. Quote
	w := doJSONReq(mux, "POST", "/fulfillment/stores/42/external-deliveries/quote", quoteBody)
	if w.Code != 200 {
		t.Fatalf("expected 200 quote, got %d: %s", w.Code, w.Body.String())
	}
	if cc := w.Header().Get("Cache-Control"); cc != "no-store" {
		t.Fatalf("expected Cache-Control: no-store, got %q", cc)
	}
	var quoted ExternalDeliveryRecord
	if err := json.Unmarshal(w.Body.Bytes(), &quoted); err != nil {
		t.Fatalf("unmarshal quote: %v", err)
	}
	if quoted.State != "quoted" || quoted.Revision != 1 || quoted.QuotedFeeMinor != 900 {
		t.Fatalf("unexpected quote result: %+v", quoted)
	}

	// 2. Idempotent retry returns same quote
	w = doJSONReq(mux, "POST", "/fulfillment/stores/42/external-deliveries/quote", quoteBody)
	if w.Code != 200 {
		t.Fatalf("expected 200 idempotent retry, got %d", w.Code)
	}
	var retry ExternalDeliveryRecord
	_ = json.Unmarshal(w.Body.Bytes(), &retry)
	if retry.ID != quoted.ID || retry.Revision != 1 {
		t.Fatalf("expected identical idempotent quote, got %+v", retry)
	}

	// 3. Conflicting idempotency key payload returns 409
	conflictBody := strings.Replace(quoteBody, "3200", "5000", 1)
	w = doJSONReq(mux, "POST", "/fulfillment/stores/42/external-deliveries/quote", conflictBody)
	if w.Code != 409 {
		t.Fatalf("expected 409 on idempotency mismatch, got %d", w.Code)
	}

	// 4. Readback
	w = doJSONReq(mux, "GET", "/fulfillment/stores/42/external-deliveries/1", "")
	if w.Code != 200 {
		t.Fatalf("expected 200 read, got %d", w.Code)
	}
	if cc := w.Header().Get("Cache-Control"); cc != "no-store" {
		t.Fatalf("expected Cache-Control: no-store on read, got %q", cc)
	}

	// 5. Confirm without consent rejected with 400
	w = doJSONReq(mux, "POST", "/fulfillment/stores/42/external-deliveries/1/confirm", `{"expectedRevision":1,"consentConfirmed":false}`)
	if w.Code != 400 {
		t.Fatalf("expected 400 without consent, got %d", w.Code)
	}

	// 6. Confirm with stale revision returns 409
	w = doJSONReq(mux, "POST", "/fulfillment/stores/42/external-deliveries/1/confirm", `{"expectedRevision":99,"consentConfirmed":true}`)
	if w.Code != 409 {
		t.Fatalf("expected 409 stale confirm, got %d", w.Code)
	}

	// 7. Confirm succeeds
	w = doJSONReq(mux, "POST", "/fulfillment/stores/42/external-deliveries/1/confirm", `{"expectedRevision":1,"consentConfirmed":true}`)
	if w.Code != 200 {
		t.Fatalf("expected 200 confirm, got %d: %s", w.Code, w.Body.String())
	}
	var confirmed ExternalDeliveryRecord
	_ = json.Unmarshal(w.Body.Bytes(), &confirmed)
	if confirmed.State != "confirmed" || confirmed.Revision != 2 || !confirmed.ConsentConfirmed {
		t.Fatalf("unexpected confirmed record: %+v", confirmed)
	}

	// 8. Cancel confirmed delivery
	w = doJSONReq(mux, "POST", "/fulfillment/stores/42/external-deliveries/1/cancel", `{"expectedRevision":2,"reason":"تم الإلغاء بطلب العميل"}`)
	if w.Code != 200 {
		t.Fatalf("expected 200 cancel, got %d: %s", w.Code, w.Body.String())
	}
	var cancelled ExternalDeliveryRecord
	_ = json.Unmarshal(w.Body.Bytes(), &cancelled)
	if cancelled.State != "cancelled" || cancelled.Revision != 3 || cancelled.CancelReason == nil {
		t.Fatalf("unexpected cancelled record: %+v", cancelled)
	}

	// 9. Double cancel returns 409
	w = doJSONReq(mux, "POST", "/fulfillment/stores/42/external-deliveries/1/cancel", `{"expectedRevision":3}`)
	if w.Code != 409 {
		t.Fatalf("expected 409 double cancel, got %d", w.Code)
	}
}

func TestExternalDeliveryRejectsGoodsValueAndBadInputs(t *testing.T) {
	store := newMemExternalDeliveryStore()
	mux, _ := newTestExternalDeliveryMux(store, 42)

	// Explicitly reject unknown field goodsValueMinor
	goodsBody := `{
		"requestId": "33333333-3333-4333-8333-333333333333",
		"pickupCity": "صنعاء",
		"pickupAddress": "شارع الزبيري",
		"recipientName": "خالد",
		"recipientPhone": "+967771234567",
		"dropoffAddress": "شارع حدة",
		"distanceMeters": 1500,
		"goodsValueMinor": 50000
	}`
	w := doJSONReq(mux, "POST", "/fulfillment/stores/42/external-deliveries/quote", goodsBody)
	if w.Code != 400 {
		t.Fatalf("expected 400 when goodsValueMinor present, got %d: %s", w.Code, w.Body.String())
	}

	// Half coordinate pair rejected
	halfCoord := `{
		"requestId": "44444444-4444-4444-8444-444444444444",
		"pickupCity": "صنعاء",
		"pickupAddress": "شارع الزبيري",
		"recipientName": "خالد",
		"recipientPhone": "+967771234567",
		"dropoffAddress": "شارع حدة",
		"dropoffLat": 15.35,
		"distanceMeters": 1500
	}`
	w = doJSONReq(mux, "POST", "/fulfillment/stores/42/external-deliveries/quote", halfCoord)
	if w.Code != 400 {
		t.Fatalf("expected 400 for unpaired lat/lng, got %d", w.Code)
	}

	// Wrong store -> 403
	w = doJSONReq(mux, "GET", "/fulfillment/stores/99/external-deliveries/1", "")
	if w.Code != 403 {
		t.Fatalf("expected 403 for non-owned store, got %d", w.Code)
	}

	// Missing record -> 404
	w = doJSONReq(mux, "GET", "/fulfillment/stores/42/external-deliveries/999", "")
	if w.Code != 404 {
		t.Fatalf("expected 404 for missing record, got %d", w.Code)
	}

	// Invalid path ID -> 400
	w = doJSONReq(mux, "GET", "/fulfillment/stores/42/external-deliveries/01", "")
	if w.Code != 400 {
		t.Fatalf("expected 400 for leading-zero id, got %d", w.Code)
	}

	// Backend error -> 503
	store.err = errors.New("db down")
	w = doJSONReq(mux, "GET", "/fulfillment/stores/42/external-deliveries/1", "")
	if w.Code != 503 {
		t.Fatalf("expected 503 on store error, got %d", w.Code)
	}
}
