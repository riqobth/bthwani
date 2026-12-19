package promotions

import (
	"net/http"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/modules/promotions/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/transporttest"
)

func TestPromotionsPersistenceOutcomes(t *testing.T) {
	for _, tc := range []struct {
		operation   string
		query       string
		body        string
		missing     int
		ownerErrors map[string]int
		call        func(Promotions, http.ResponseWriter, *http.Request)
	}{
		{"ListStoreCoupons", "ListStoreCoupons", ``, 404, nil, func(a Promotions, w http.ResponseWriter, r *http.Request) { a.ListStoreCoupons(w, r, 7) }},
		{"ListOperatorCoupons", "OperatorListCoupons", ``, 0, nil, func(a Promotions, w http.ResponseWriter, r *http.Request) { a.ListOperatorCoupons(w, r) }},
		{"CreateStoreCoupon", "CreateStoreCoupon", `{"code":"  offer  ","title":"خصم","discountType":"fixed_minor","discountValue":20,"currency":"yer","minSubtotalMinor":0,"maxRedemptions":5,"startsAt":"2026-12-19T00:00:00Z","expiresAt":"2026-12-31T00:00:00Z","active":true}`, 404, map[string]int{"22023": 400, "23505": 409}, func(a Promotions, w http.ResponseWriter, r *http.Request) { a.CreateStoreCoupon(w, r, 7) }},
		{"SetStoreCouponState", "SetStoreCouponActive", `{"revision":2,"active":false}`, 404, map[string]int{"22023": 400, "40001": 409}, func(a Promotions, w http.ResponseWriter, r *http.Request) { a.SetStoreCouponState(w, r, 7, 8) }},
		{"ValidateStoreCoupon", "ValidateStoreCoupon", `{"code":"OFFER","subtotalMinor":100,"currency":"YER"}`, 0, nil, func(a Promotions, w http.ResponseWriter, r *http.Request) { a.ValidateStoreCoupon(w, r, 7) }},
	} {
		t.Run(tc.operation, func(t *testing.T) {
			transporttest.CheckJSONQueryOutcome(t, tc.query, tc.body, tc.missing, tc.ownerErrors, func(db transporttest.JSONQuery) http.HandlerFunc {
				a := Promotions{queries: queries.New(db), requireLinkedSubject: transporttest.LinkedSubject, requireOperator: transporttest.LinkedSubject}
				return func(w http.ResponseWriter, r *http.Request) { tc.call(a, w, r) }
			})
		})
	}
}
