package promotions

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"strings"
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

func TestCouponCommandsRejectInvalidTermsBeforePersistence(t *testing.T) {
	a := Promotions{requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("88881000-0000-4000-8000-000000000001"), true
	}}
	create := func(w http.ResponseWriter, r *http.Request) { a.CreateStoreCoupon(w, r, 7) }
	state := func(w http.ResponseWriter, r *http.Request) { a.SetStoreCouponState(w, r, 7, 8) }
	quote := func(w http.ResponseWriter, r *http.Request) { a.ValidateStoreCoupon(w, r, 7) }
	for _, tc := range []struct {
		name, data string
		call       http.HandlerFunc
	}{
		{"no payload", "", create},
		{"short code", `{"code":"X","title":"خصم","discountType":"percent_bps","discountValue":20}`, create},
		{"unknown discount", `{"code":"OFFER","title":"خصم","discountType":"unknown","discountValue":20}`, create},
		{"missing fixed currency", `{"code":"OFFER","title":"خصم","discountType":"fixed_minor","discountValue":20}`, create},
		{"invalid cap", `{"code":"OFFER","title":"خصم","discountType":"percent_bps","discountValue":20,"maxRedemptions":0}`, create},
		{"invalid state JSON", "{", state},
		{"invalid quote JSON", "{", quote},
		{"invalid quote currency", `{"code":"OFFER","subtotalMinor":100,"currency":"YE"}`, quote},
		{"invalid create scope", `{}`, func(w http.ResponseWriter, r *http.Request) { a.CreateStoreCoupon(w, r, 0) }},
		{"invalid state scope", `{}`, func(w http.ResponseWriter, r *http.Request) { a.SetStoreCouponState(w, r, 7, 0) }},
		{"invalid preview scope", `{}`, func(w http.ResponseWriter, r *http.Request) { a.ValidateStoreCoupon(w, r, 0) }},
		{"invalid list scope", `{}`, func(w http.ResponseWriter, r *http.Request) { a.ListStoreCoupons(w, r, 0) }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			r := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tc.data))
			if tc.data == "" {
				r.Body = nil
			}
			rec := httptest.NewRecorder()
			tc.call(rec, r)
			if rec.Code != 400 {
				t.Fatalf("expected HTTP 400, got %d: %s", rec.Code, rec.Body)
			}
		})
	}
}
