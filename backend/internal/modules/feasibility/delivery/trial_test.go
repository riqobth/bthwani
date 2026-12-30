package delivery

import (
	"encoding/json"
	"net/http"
	"testing"
	"time"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDeliveryStudyTrialOrderFee(t *testing.T) {
	s := New(testIdentity{})
	now := time.Date(2026, 12, 28, 18, 0, 0, 0, time.UTC)
	s.now = func() time.Time { return now }
	m := studyMux(s)
	m.HandleFunc("POST /development/delivery-study/preview-order-fee", s.PreviewDeliveryStudyOrderFee)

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

}
