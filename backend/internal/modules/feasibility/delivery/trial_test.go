package delivery

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDeliveryStudyTrialOrderFeeAndWheel(t *testing.T) {
	s := New(testIdentity{})
	now := time.Date(2026, 12, 28, 18, 0, 0, 0, time.UTC)
	s.now = func() time.Time { return now }
	m := studyMux(s)
	m.HandleFunc("POST /development/delivery-study/preview-order-fee", s.PreviewDeliveryStudyOrderFee)
	m.HandleFunc("POST /development/delivery-study/wheel-spin", s.SpinDeliveryStudyWheel)

	// Without active subscription: delivery fee is not covered.
	res := request(m, "POST", "/development/delivery-study/preview-order-fee", "customer",
		`{"storeId":"restaurant-1","subtotalMinor":5000,"baseDeliveryFeeMinor":400}`)
	if res.Code != http.StatusOK {
		t.Fatalf("expected 200 without sub, got %d", res.Code)
	}
	var fee httpapi.DeliveryStudyOrderFeeResult
	if err := json.Unmarshal(res.Body.Bytes(), &fee); err != nil {
		t.Fatalf("decode failed: %v", err)
	}
	if fee.Covered || fee.NetFeeMinor != 400 || !fee.SyntheticOnly || !fee.CommercialActivationPending {
		t.Fatalf("unexpected fee result without sub: %+v", fee)
	}

	// Start basic plan (4 deliveries, minimum 0).
	if got := request(m, "POST", "/development/delivery-study/subscription", "customer",
		`{"planId":"basic","revision":1,"consent":true}`).Code; got != http.StatusOK {
		t.Fatalf("expected 200 starting basic plan, got %d", got)
	}

	// Consume one synthetic delivery fee.
	res = request(m, "POST", "/development/delivery-study/preview-order-fee", "customer",
		`{"storeId":"restaurant-1","orderId":"trial-order-1","subtotalMinor":5000,"baseDeliveryFeeMinor":400,"consume":true}`)
	if res.Code != http.StatusOK {
		t.Fatalf("expected 200 consuming trial delivery, got %d", res.Code)
	}
	if err := json.Unmarshal(res.Body.Bytes(), &fee); err != nil {
		t.Fatalf("decode failed: %v", err)
	}
	if !fee.Covered || fee.NetFeeMinor != 0 || fee.DiscountMinor != 400 || fee.RemainingDeliveries != 3 {
		t.Fatalf("unexpected fee result with active sub: %+v", fee)
	}

	// Replay same order ID is idempotent (remaining deliveries stays 3).
	res = request(m, "POST", "/development/delivery-study/preview-order-fee", "customer",
		`{"storeId":"restaurant-1","orderId":"trial-order-1","subtotalMinor":5000,"baseDeliveryFeeMinor":400,"consume":true}`)
	if err := json.Unmarshal(res.Body.Bytes(), &fee); err != nil || fee.RemainingDeliveries != 3 {
		t.Fatalf("expected idempotent order replay with 3 remaining, got %+v err=%v", fee, err)
	}

	// Wheel spin succeeds once per customer, second attempt returns 409.
	spin1 := httptest.NewRecorder()
	req1 := httptest.NewRequest("POST", "/development/delivery-study/wheel-spin", strings.NewReader("{}"))
	req1.Header.Set("X-Test-Role", "customer")
	m.ServeHTTP(spin1, req1)
	if spin1.Code != http.StatusOK {
		t.Fatalf("expected 200 on first wheel spin, got %d", spin1.Code)
	}
	var wheel httpapi.DeliveryStudyWheelSpinResult
	if err := json.Unmarshal(spin1.Body.Bytes(), &wheel); err != nil {
		t.Fatalf("decode wheel failed: %v", err)
	}
	if !wheel.SyntheticOnly || !wheel.CommercialActivationPending {
		t.Fatalf("expected synthetic/commercial-pending flags on wheel result: %+v", wheel)
	}

	spin2 := httptest.NewRecorder()
	req2 := httptest.NewRequest("POST", "/development/delivery-study/wheel-spin", strings.NewReader("{}"))
	req2.Header.Set("X-Test-Role", "customer")
	m.ServeHTTP(spin2, req2)
	if spin2.Code != http.StatusConflict {
		t.Fatalf("expected 409 on repeat wheel spin, got %d", spin2.Code)
	}
}
