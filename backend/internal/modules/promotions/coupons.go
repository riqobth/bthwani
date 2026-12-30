package promotions

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"strings"
	"time"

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
		body.DiscountType != httpapi.CreateStoreCouponInputDiscountTypePercentBps && body.DiscountType != httpapi.CreateStoreCouponInputDiscountTypeBuyXGetY {
		httpapi.WriteError(w, 400)
		return
	}
	if (body.DiscountType != httpapi.CreateStoreCouponInputDiscountTypeFixedMinor && body.DiscountValue > 10000) ||
		(body.DiscountType == httpapi.CreateStoreCouponInputDiscountTypeBuyXGetY) != (body.QuantityOffer != nil) {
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
	params := queries.CreateStoreCouponParams{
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
		FirstOrder:       body.FirstOrderOnly != nil && *body.FirstOrderOnly,
	}
	var raw []byte
	var err error
	var requestID pgtype.UUID
	var digest []byte
	if body.RecipientCode != nil || body.RequestId != nil {
		if body.RecipientCode == nil || body.RequestId == nil || *body.RequestId == [16]byte{} ||
			len(*body.RecipientCode) != 64 || strings.ToLower(*body.RecipientCode) != *body.RecipientCode {
			httpapi.WriteError(w, 400)
			return
		}
		if _, err := hex.DecodeString(*body.RecipientCode); err != nil {
			httpapi.WriteError(w, 400)
			return
		}
		hash := sha256.Sum256([]byte(*body.RecipientCode))
		digest = hash[:]
		requestID = pgtype.UUID{Bytes: *body.RequestId, Valid: true}
	}
	if q := body.QuantityOffer; q != nil {
		raw, err = a.queries.CreateQuantityStoreCoupon(r.Context(), queries.CreateQuantityStoreCouponParams{
			Subject: params.Subject, TargetStore: id, CouponCode: code, CouponTitle: title,
			RewardBps: body.DiscountValue, MinSub: params.MinSubtotalMinor, MaxRed: maxRed,
			Active: body.Active, StartsAt: startsAt, ExpiresAt: expiresAt, FirstOrder: params.FirstOrder,
			BuyQty: q.BuyQuantity, RewardQty: q.RewardQuantity, Qualifying: q.QualifyingItemIds,
			Rewards: q.RewardItemIds, RequestID: requestID, CodeDigest: digest,
		})
	} else if requestID.Valid {
		raw, err = a.queries.CreateBoundStoreCoupon(r.Context(), queries.CreateBoundStoreCouponParams{
			Subject: params.Subject, TargetStore: id, CouponCode: code, CouponTitle: title,
			DiscountType: params.DiscountType, DiscountValue: params.DiscountValue, Currency: currency,
			MinSubtotalMinor: params.MinSubtotalMinor, MaxRedemptions: maxRed, Active: body.Active,
			StartsAt: startsAt, ExpiresAt: expiresAt, FirstOrder: params.FirstOrder,
			RequestID: requestID, CodeDigest: digest,
		})
	} else {
		raw, err = a.queries.CreateStoreCoupon(r.Context(), params)
	}
	if err != nil {
		switch httpapi.PGCode(err) {
		case "22023":
			httpapi.WriteError(w, 400)
		case "23505":
			httpapi.WriteError(w, 409)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if string(raw) == "400" || string(raw) == "409" {
		if string(raw) == "400" {
			httpapi.WriteError(w, 400)
		} else {
			httpapi.WriteError(w, 409)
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
	if string(created.DiscountType) != string(body.DiscountType) {
		httpapi.WriteError(w, 409)
		return
	}
	httpapi.WriteJSON(w, 201, created)
}

func (a Promotions) IssueStoreCouponRecipient(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var secret [32]byte
	if _, err := rand.Read(secret[:]); err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	code := hex.EncodeToString(secret[:])
	digest := sha256.Sum256([]byte(code))
	raw, err := a.queries.IssueCustomerCouponCode(r.Context(), queries.IssueCustomerCouponCodeParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id, CodeDigest: digest[:],
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "401", "404", "429", "400":
		status := map[string]int{"401": 401, "404": 404, "429": 429, "400": 400}[string(raw)]
		httpapi.WriteError(w, status)
		return
	}
	var result httpapi.CouponRecipientCode
	if json.Unmarshal(raw, &result) != nil || result.ExpiresAt.IsZero() {
		httpapi.WriteError(w, 503)
		return
	}
	result.Code = code
	httpapi.WriteJSON(w, 201, result)
}

func (a Promotions) RevokeStoreCouponRecipient(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	revoked, err := a.queries.RevokeCustomerCouponCode(r.Context(), queries.RevokeCustomerCouponCodeParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if !revoked {
		httpapi.WriteError(w, 401)
		return
	}
	w.WriteHeader(http.StatusNoContent)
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
		switch httpapi.PGCode(err) {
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
	a.validateStoreCoupon(w, r, id, pgtype.UUID{})
}

func (a Promotions) ValidateCustomerStoreCoupon(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	a.validateStoreCoupon(w, r, id, pgtype.UUID{Bytes: subject, Valid: true})
}

func (a Promotions) validateStoreCoupon(w http.ResponseWriter, r *http.Request, id int64, subject pgtype.UUID) {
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
	var raw []byte
	var err error
	if body.Items != nil {
		items, marshalErr := json.Marshal(*body.Items)
		if marshalErr != nil {
			httpapi.WriteError(w, 400)
			return
		}
		raw, err = a.queries.QuantityPrivateQuote(r.Context(), queries.QuantityPrivateQuoteParams{
			Subject: subject, StoreID: id, Code: strings.TrimSpace(body.Code), Subtotal: body.SubtotalMinor,
			Currency: strings.ToUpper(strings.TrimSpace(body.Currency)), Items: items,
		})
	} else if subject.Valid {
		raw, err = a.queries.CustomerCouponValidation(r.Context(), queries.CustomerCouponValidationParams{
			Subject: subject, StoreID: id, Code: strings.TrimSpace(body.Code), Subtotal: body.SubtotalMinor, Currency: strings.ToUpper(strings.TrimSpace(body.Currency)),
		})
	} else {
		raw, err = a.queries.ValidateStoreCoupon(r.Context(), queries.ValidateStoreCouponParams{
			TargetStore: id, CouponCode: strings.TrimSpace(body.Code), SubtotalMinor: body.SubtotalMinor, OrderCurrency: strings.ToUpper(strings.TrimSpace(body.Currency)),
		})
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "409" {
		httpapi.WriteError(w, 409)
		return
	}
	if string(raw) == "401" {
		httpapi.WriteError(w, 401)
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

func (a Promotions) SetStoreCouponSchedule(w http.ResponseWriter, r *http.Request, id, couponID int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(couponID) {
		httpapi.WriteError(w, 400)
		return
	}
	if r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeNullableObjectFields(r.Body, 4096, []string{"startsAt", "expiresAt"}, "revision", "startsAt", "expiresAt")
	revision, revisionOK := httpapi.ParseStrictInt64(fields["revision"], 1, 9007199254740991)
	parseTime := func(v any) (pgtype.Timestamptz, bool) {
		if v == nil {
			return pgtype.Timestamptz{}, true
		}
		text, ok := v.(string)
		if !ok {
			return pgtype.Timestamptz{}, false
		}
		t, err := time.Parse(time.RFC3339Nano, text)
		return pgtype.Timestamptz{Time: t, Valid: err == nil}, err == nil
	}
	start, startOK := parseTime(fields["startsAt"])
	end, endOK := parseTime(fields["expiresAt"])
	if !valid || !revisionOK || !startOK || !endOK || (start.Valid && end.Valid && !end.Time.After(start.Time)) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SetStoreCouponSchedule(r.Context(), queries.SetStoreCouponScheduleParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, CouponID: couponID,
		ExpectedRevision: revision, StartsAt: start, ExpiresAt: end,
	})
	if err != nil {
		switch httpapi.PGCode(err) {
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
	var coupon httpapi.StoreCoupon
	if json.Unmarshal(raw, &coupon) != nil || coupon.Id != couponID || coupon.StoreId != id || coupon.Revision != revision+1 {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, coupon)
}

// PreviewStoreCoupon evaluates a new draft without creating or redeeming a coupon.
func (a Promotions) PreviewStoreCoupon(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.PreviewStoreCouponInput
	if !decodeBody(w, r, &body) {
		return
	}
	c := body.Coupon
	if body.SubtotalMinor < 1 || body.SubtotalMinor > 9007199254740991 || len(body.Currency) != 3 ||
		!c.DiscountType.Valid() || c.DiscountValue < 1 || c.DiscountValue > 9007199254740991 ||
		c.MinSubtotalMinor < 0 || c.MinSubtotalMinor > 9007199254740991 {
		httpapi.WriteError(w, 400)
		return
	}
	var currency pgtype.Text
	if c.Currency != nil {
		currency = pgtype.Text{String: *c.Currency, Valid: true}
	}
	var maximum pgtype.Int4
	if c.MaxRedemptions != nil {
		maximum = pgtype.Int4{Int32: *c.MaxRedemptions, Valid: true}
	}
	var starts, expires pgtype.Timestamptz
	if c.StartsAt != nil {
		starts = pgtype.Timestamptz{Time: *c.StartsAt, Valid: true}
	}
	if c.ExpiresAt != nil {
		expires = pgtype.Timestamptz{Time: *c.ExpiresAt, Valid: true}
	}
	raw, err := a.queries.PreviewStoreCoupon(r.Context(), queries.PreviewStoreCouponParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, Code: c.Code, Title: c.Title,
		Kind: string(c.DiscountType), Value: c.DiscountValue, Currency: currency, Minimum: c.MinSubtotalMinor,
		Maximum: maximum, Active: c.Active, Starts: starts, Expires: expires, Subtotal: body.SubtotalMinor, OrderCurrency: body.Currency,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "", "null":
		httpapi.WriteError(w, 404)
		return
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var result httpapi.CouponValidationResult
	if json.Unmarshal(raw, &result) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}
