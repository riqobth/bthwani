package promotions

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestPromotionsAuthAndValidation(t *testing.T) {
	deny := func(status int) func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, status)
			return uuid.Nil, false
		}
	}
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("89971000-0000-4000-8000-000000000001"), true
	}

	t.Run("list store coupons requires linked subject", func(t *testing.T) {
		p := Promotions{requireLinkedSubject: deny(401)}
		rec := httptest.NewRecorder()
		p.ListStoreCoupons(rec, httptest.NewRequest(http.MethodGet, "/stores/1/coupons", nil), 1)
		if rec.Code != 401 {
			t.Fatalf("expected 401, got %d", rec.Code)
		}
	})

	t.Run("create store coupon rejects percent over 10000", func(t *testing.T) {
		p := Promotions{requireLinkedSubject: allow}
		body := `{"code":"OVER","title":"نسبة غير صالحة","discountType":"percent_bps","discountValue":15000,"minSubtotalMinor":0,"active":true}`
		rec := httptest.NewRecorder()
		p.CreateStoreCoupon(rec, httptest.NewRequest(http.MethodPost, "/stores/1/coupons", bytes.NewBufferString(body)), 1)
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})

	t.Run("set store coupon state rejects invalid revision", func(t *testing.T) {
		p := Promotions{requireLinkedSubject: allow}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/stores/1/coupons/2/state", bytes.NewBufferString(`{"revision":0,"active":false}`))
		p.SetStoreCouponState(rec, req, 1, 2)
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})

	t.Run("operator list coupons requires operator", func(t *testing.T) {
		p := Promotions{requireOperator: deny(403)}
		rec := httptest.NewRecorder()
		p.ListOperatorCoupons(rec, httptest.NewRequest(http.MethodGet, "/operator/promotions/coupons", nil))
		if rec.Code != 403 {
			t.Fatalf("expected 403, got %d", rec.Code)
		}
	})

	t.Run("public validate rejects negative subtotal", func(t *testing.T) {
		p := Promotions{}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/public/stores/1/coupons/validate", bytes.NewBufferString(`{"code":"SAVE","subtotalMinor":-10,"currency":"YER"}`))
		p.ValidateStoreCoupon(rec, req, 1)
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})
}
