package promotions

import (
	"encoding/json"
	"errors"
	"net/http"
	"strings"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/promotions/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeBody(w http.ResponseWriter, r *http.Request, dst any) bool {
	if r.Body == nil {
		httpapi.WriteError(w, 400)
		return false
	}
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16<<10))
	dec.DisallowUnknownFields()
	if err := dec.Decode(dst); err != nil {
		httpapi.WriteError(w, 400)
		return false
	}
	return true
}

func pgErrCode(err error) string {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		return pgErr.Code
	}
	return ""
}

func (a Promotions) ListStoreCoupons(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ListStoreCoupons(r.Context(), queries.ListStoreCouponsParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore: id,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var items []httpapi.StoreCoupon
	if json.Unmarshal(raw, &items) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, items)
}

func (a Promotions) CreateStoreCoupon(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.CreateStoreCouponInput
	if !decodeBody(w, r, &body) {
		return
	}
	code := strings.ToUpper(strings.TrimSpace(body.Code))
	title := strings.TrimSpace(body.Title)
	if len(code) < 3 || len(code) > 32 || len(title) == 0 || body.DiscountValue <= 0 || body.MinSubtotalMinor < 0 {
		httpapi.WriteError(w, 400)
		return
	}
	if body.DiscountType != httpapi.CreateStoreCouponInputDiscountTypeFixedMinor &&
		body.DiscountType != httpapi.CreateStoreCouponInputDiscountTypePercentBps {
		httpapi.WriteError(w, 400)
		return
	}
	if body.DiscountType == httpapi.CreateStoreCouponInputDiscountTypePercentBps && body.DiscountValue > 10000 {
		httpapi.WriteError(w, 400)
		return
	}
	var currency pgtype.Text
	if body.DiscountType == httpapi.CreateStoreCouponInputDiscountTypeFixedMinor {
		if body.Currency == nil || len(strings.TrimSpace(*body.Currency)) != 3 {
			httpapi.WriteError(w, 400)
			return
		}
		currency = pgtype.Text{String: strings.ToUpper(strings.TrimSpace(*body.Currency)), Valid: true}
	}
	var maxRed pgtype.Int4
	if body.MaxRedemptions != nil {
		if *body.MaxRedemptions <= 0 {
			httpapi.WriteError(w, 400)
			return
		}
		maxRed = pgtype.Int4{Int32: *body.MaxRedemptions, Valid: true}
	}
	var startsAt, expiresAt pgtype.Timestamptz
	if body.StartsAt != nil {
		startsAt = pgtype.Timestamptz{Time: *body.StartsAt, Valid: true}
	}
	if body.ExpiresAt != nil {
		expiresAt = pgtype.Timestamptz{Time: *body.ExpiresAt, Valid: true}
	}
	raw, err := a.queries.CreateStoreCoupon(r.Context(), queries.CreateStoreCouponParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore:      id,
		CouponCode:       code,
		CouponTitle:      title,
		DiscountType:     string(body.DiscountType),
		DiscountValue:    body.DiscountValue,
		Currency:         currency,
		MinSubtotalMinor: body.MinSubtotalMinor,
		MaxRedemptions:   maxRed,
		Active:           body.Active,
		StartsAt:         startsAt,
		ExpiresAt:        expiresAt,
	})
	if err != nil {
		switch pgErrCode(err) {
		case "22023":
			httpapi.WriteError(w, 400)
		case "23505":
			httpapi.WriteError(w, 409)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var created httpapi.StoreCoupon
	if json.Unmarshal(raw, &created) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 201, created)
}

func (a Promotions) SetStoreCouponState(w http.ResponseWriter, r *http.Request, id int64, couponId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(couponId) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.SetStoreCouponStateInput
	if !decodeBody(w, r, &body) {
		return
	}
	if body.Revision < 1 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SetStoreCouponActive(r.Context(), queries.SetStoreCouponActiveParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore:      id,
		CouponID:         couponId,
		ExpectedRevision: body.Revision,
		NextActive:       body.Active,
	})
	if err != nil {
		switch pgErrCode(err) {
		case "40001":
			httpapi.WriteError(w, 409)
		case "22023":
			httpapi.WriteError(w, 400)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var updated httpapi.StoreCoupon
	if json.Unmarshal(raw, &updated) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, updated)
}

func (a Promotions) ValidateStoreCoupon(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.ValidateStoreCouponInput
	if !decodeBody(w, r, &body) {
		return
	}
	if body.SubtotalMinor < 0 || len(strings.TrimSpace(body.Currency)) != 3 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ValidateStoreCoupon(r.Context(), queries.ValidateStoreCouponParams{
		TargetStore:   id,
		CouponCode:    strings.TrimSpace(body.Code),
		SubtotalMinor: body.SubtotalMinor,
		OrderCurrency: strings.ToUpper(strings.TrimSpace(body.Currency)),
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var result httpapi.CouponValidationResult
	if json.Unmarshal(raw, &result) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}

func (a Promotions) ListOperatorCoupons(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	raw, err := a.queries.OperatorListCoupons(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var items []httpapi.OperatorStoreCoupon
	if json.Unmarshal(raw, &items) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, items)
}
