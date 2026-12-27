package finance

import (
	"bytes"
	"encoding/json"
	"net/http"
	"regexp"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func returnPageCursor(r *http.Request, key string) (pgtype.Int8, bool) {
	query := r.URL.Query()
	values, present := query[key]
	if !present {
		return pgtype.Int8{}, true
	}
	if len(values) != 1 {
		return pgtype.Int8{}, false
	}
	id, err := strconv.ParseInt(values[0], 10, 64)
	if err != nil || !httpapi.ValidSafeID(id) || strconv.FormatInt(id, 10) != values[0] {
		return pgtype.Int8{}, false
	}
	return pgtype.Int8{Int64: id, Valid: true}, true
}

func (a Finance) ListReturnPaymentEvidence(w http.ResponseWriter, r *http.Request, params httpapi.ListReturnPaymentEvidenceParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	beforeOrder, orderOK := returnPageCursor(r, "beforeOrder")
	beforeItem, itemOK := returnPageCursor(r, "beforeItem")
	if !orderOK || !itemOK || beforeOrder.Valid != beforeItem.Valid ||
		len(r.URL.Query()["includeAttestation"]) > 1 || len(r.URL.Query()["includeCoupon"]) > 1 ||
		len(r.URL.Query()["includeMeasured"]) > 1 {
		httpapi.WriteError(w, 400)
		return
	}
	includeMeasured := params.IncludeMeasured != nil && *params.IncludeMeasured
	includeCoupon := params.IncludeCoupon != nil && *params.IncludeCoupon
	includeAttestation := params.IncludeAttestation != nil && *params.IncludeAttestation
	result := httpapi.ReturnPaymentEvidencePage{Items: []httpapi.ReturnPaymentEvidence{}}
	if includeCoupon {
		included := true
		result.CouponEvidenceIncluded = &included
	}
	seen := make(map[[2]int64]bool)
	if beforeOrder.Valid {
		seen[[2]int64{beforeOrder.Int64, beforeItem.Int64}] = true
	}
	for {
		var raw []byte
		var err error
		actor := pgtype.UUID{Bytes: subject, Valid: true}
		if includeCoupon {
			raw, err = a.queries.ReadReturnPaymentEvidenceWithCoupons(r.Context(), financequeries.ReadReturnPaymentEvidenceWithCouponsParams{
				Subject: actor, BeforeOrder: beforeOrder, BeforeItem: beforeItem, IncludeAttestation: includeAttestation,
			})
		} else {
			raw, err = a.queries.ReadReturnPaymentEvidence(r.Context(), financequeries.ReadReturnPaymentEvidenceParams{
				Subject: actor, BeforeOrder: beforeOrder, BeforeItem: beforeItem, IncludeAttestation: includeAttestation,
			})
		}
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		switch string(raw) {
		case "400":
			httpapi.WriteError(w, 400)
			return
		case "403":
			httpapi.WriteError(w, 403)
			return
		case "404":
			httpapi.WriteError(w, 404)
			return
		case "503":
			httpapi.WriteError(w, 503)
			return
		}
		page, valid := parseMeasuredReturnPage(raw, includeCoupon)
		if !valid {
			httpapi.WriteError(w, 503)
			return
		}
		for _, row := range page.Items {
			key := [2]int64{row.OrderId, row.ItemId}
			if seen[key] {
				httpapi.WriteError(w, 503)
				return
			}
			seen[key] = true
			if row.MeasuredQuantity != nil && !includeMeasured {
				continue
			}
			if len(result.Items) == 20 {
				result.More = true
				httpapi.WriteJSON(w, 200, result)
				return
			}
			if !includeMeasured {
				row.MeasuredQuantity = nil
			}
			result.Items = append(result.Items, row)
		}
		if !page.More {
			httpapi.WriteJSON(w, 200, result)
			return
		}
		if includeMeasured {
			result.More = true
			httpapi.WriteJSON(w, 200, result)
			return
		}
		last := page.Items[len(page.Items)-1]
		beforeOrder = pgtype.Int8{Int64: last.OrderId, Valid: true}
		beforeItem = pgtype.Int8{Int64: last.ItemId, Valid: true}
	}
}

// parseMeasuredReturnPage checks the physical snapshot before it can be displayed or used.
func parseMeasuredReturnPage(raw []byte, includeCoupon bool) (httpapi.ReturnPaymentEvidencePage, bool) {
	var page httpapi.ReturnPaymentEvidencePage
	var source struct {
		Items []struct {
			MeasuredQuantity json.RawMessage `json:"measuredQuantity"`
		} `json:"items"`
	}
	if json.Unmarshal(raw, &page) != nil || json.Unmarshal(raw, &source) != nil || page.Items == nil ||
		len(page.Items) > 20 || (page.More && len(page.Items) != 20) ||
		(includeCoupon && (page.CouponEvidenceIncluded == nil || !*page.CouponEvidenceIncluded)) {
		return page, false
	}
	for i, row := range page.Items {
		if !httpapi.ValidSafeID(row.OrderId) || !httpapi.ValidSafeID(row.ItemId) || !httpapi.ValidSafeID(row.StoreId) {
			return page, false
		}
		if len(source.Items[i].MeasuredQuantity) == 0 {
			continue
		}
		fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(bytes.NewReader(source.Items[i].MeasuredQuantity), 1024,
			[]string{"kind", "baseUnit", "requestedBase", "basisBase", "rateMinor", "currency", "offerRevision", "amountMinor"}, nil)
		m, valid := httpapi.ParseMeasuredQuantity(fields)
		if !ok || !valid || row.MeasuredQuantity == nil || *row.MeasuredQuantity != m ||
			row.SoldQuantity != 1 || row.ReturnedQuantity != 1 || row.Coupon != nil ||
			row.Currency != m.Currency || row.LineTotalMinor != m.AmountMinor || row.OrderTotalMinor != m.AmountMinor {
			return page, false
		}
	}
	return page, true
}

var returnEvidenceVersion = regexp.MustCompile("^[a-f0-9]{64}$")

func (a Finance) AttestReturnPaymentEvidence(w http.ResponseWriter, r *http.Request, id, itemId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(itemId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 2048, []string{"version"}, []string{"couponReviewed", "measuredQuantity"})
	version, versionOK := fields["version"].(string)
	couponReviewed, couponOK := fields["couponReviewed"].(bool)
	if !ok || !versionOK || !returnEvidenceVersion.MatchString(version) ||
		(fields["couponReviewed"] != nil && (!couponOK || !couponReviewed)) {
		httpapi.WriteError(w, 400)
		return
	}
	var measurement json.RawMessage
	if value, present := fields["measuredQuantity"]; present {
		m, valid := httpapi.ParseMeasuredQuantity(value)
		if !valid || fields["couponReviewed"] != nil {
			httpapi.WriteError(w, 400)
			return
		}
		measurement, _ = json.Marshal(m)
	}
	var raw []byte
	var err error
	if measurement != nil {
		raw, err = a.queries.AttestReturnMeasuredEvidence(r.Context(), financequeries.AttestReturnMeasuredEvidenceParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: id, TargetItem: itemId,
			ExpectedVersion: version, ReviewedQuantity: measurement,
		})
	} else if couponReviewed {
		raw, err = a.queries.AttestReturnCouponEvidence(r.Context(), financequeries.AttestReturnCouponEvidenceParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: id, TargetItem: itemId, ExpectedVersion: version,
		})
	} else {
		raw, err = a.queries.AttestReturnEvidence(r.Context(), financequeries.AttestReturnEvidenceParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: id, TargetItem: itemId, ExpectedVersion: version,
		})
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "403":
		httpapi.WriteError(w, 403)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var receipt httpapi.ReturnEvidenceAttestation
	if json.Unmarshal(raw, &receipt) != nil || receipt.Version != version || string(receipt.State) != "recorded" ||
		receipt.RecordedAt == nil || receipt.RecordedAt.IsZero() {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, receipt)
}
