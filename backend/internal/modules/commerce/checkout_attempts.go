package commerce

import (
	"bytes"
	"encoding/json"
	"net/http"
	"sort"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// Canonicalize line ordering, not the reviewed values or original identity.
func checkoutBody(input httpapi.CreateOrderInput) ([]byte, error) {
	sort.Slice(input.Items, func(i, j int) bool { return input.Items[i].ItemId < input.Items[j].ItemId })
	return json.Marshal(input)
}

// Validate the reviewed intent's own arithmetic before persisting it. Current
// availability and price are still revalidated by order creation.
func validReviewedCheckout(input httpapi.CreateOrderInput) bool {
	if len(input.Items) == 0 || input.Items[0].Expected == nil {
		return false
	}
	currency := input.Items[0].Expected.Currency
	var total int64
	for _, item := range input.Items {
		if item.Expected == nil || item.Expected.Currency != currency || item.Quantity < 1 {
			return false
		}
		if item.Expected.PriceMinor < 0 || item.Expected.PriceMinor > (9007199254740991-total)/int64(item.Quantity) {
			return false
		}
		total += item.Expected.PriceMinor * int64(item.Quantity)
	}
	if input.ExpectedTotalMinor != nil &&
		(input.CouponCode == nil && *input.ExpectedTotalMinor != total ||
			input.CouponCode != nil && *input.ExpectedTotalMinor > total) {
		return false
	}
	if input.WalletMinor != nil && *input.WalletMinor >= total {
		return false
	}
	if input.HandoverMethod != nil && *input.HandoverMethod == httpapi.HandoverMethodDelivery && total == 0 {
		return false
	}
	if input.HandoverMethod != nil && *input.HandoverMethod == httpapi.HandoverMethodPickup && input.DeliverySource != nil {
		return false
	}
	return true
}

func (a Commerce) SaveCheckoutAttempt(w http.ResponseWriter, r *http.Request) {
	a.saveCheckoutAttempt(w, r, nil)
}

func (a Commerce) SaveCheckoutJourneyStore(w http.ResponseWriter, r *http.Request, params httpapi.SaveCheckoutJourneyStoreParams) {
	a.saveCheckoutAttempt(w, r, &params.JourneyId)
}

func (a Commerce) saveCheckoutAttempt(w http.ResponseWriter, r *http.Request, journeyID *uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) || (journeyID != nil && *journeyID == uuid.Nil) {
		httpapi.WriteError(w, 400)
		return
	}
	input, _, _, ok := decodeCreateOrder(r.Body)
	if !ok || input.CampaignId != nil && !campaignSourceRequested(r) || input.WalletMinor != nil && !mixedTenderRequested(r) || !validReviewedCheckout(input) || input.Items[0].MeasuredQuantity != nil && !measuredQuantityRequested(r) {
		httpapi.WriteError(w, 400)
		return
	}
	reviewed, err := checkoutBody(input)
	if err != nil || len(reviewed) > 65536 {
		httpapi.WriteError(w, 400)
		return
	}
	owner := pgtype.UUID{Bytes: subject, Valid: true}
	requestKey := pgtype.UUID{Bytes: input.RequestId, Valid: true}
	var result int64
	if journeyID == nil {
		result, err = a.queries.SaveCheckoutAttempt(r.Context(), commercequeries.SaveCheckoutAttemptParams{Subject: owner, RequestKey: requestKey, Reviewed: reviewed})
	} else {
		result, err = a.queries.SaveCheckoutJourneyStore(r.Context(), commercequeries.SaveCheckoutJourneyStoreParams{Subject: owner,
			JourneyKey: pgtype.UUID{Bytes: *journeyID, Valid: true}, RequestKey: requestKey, Reviewed: reviewed})
	}
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case result == -4:
		httpapi.WriteError(w, 403)
	case result != 1:
		httpapi.WriteError(w, 409)
	default:
		httpapi.WriteJSON(w, 200, input)
	}
}

// A legacy client cannot safely resume a pinned checkout after dropping its
// coordinates. Keep the original command intact and require the newer client.
func hasDeliveryPin(value any) bool {
	switch v := value.(type) {
	case map[string]any:
		if _, present := v["savedAddressId"]; present {
			return true
		}
		if d, ok := v["deliveryDestination"].(map[string]any); ok {
			if _, present := d["latitude"]; present {
				return true
			}
			if _, present := d["longitude"]; present {
				return true
			}
		}
		for _, child := range v {
			if hasDeliveryPin(child) {
				return true
			}
		}
	case []any:
		for _, child := range v {
			if hasDeliveryPin(child) {
				return true
			}
		}
	}
	return false
}
func hasMeasuredQuantity(value any) bool {
	switch v := value.(type) {
	case map[string]any:
		if _, ok := v["measuredQuantity"]; ok {
			return true
		}
		for _, child := range v {
			if hasMeasuredQuantity(child) {
				return true
			}
		}
	case []any:
		for _, child := range v {
			if hasMeasuredQuantity(child) {
				return true
			}
		}
	}
	return false
}
func hasMixedCheckout(value any) bool {
	switch v := value.(type) {
	case map[string]any:
		if v["paymentMode"] == "mixed" {
			return true
		}
		for _, child := range v {
			if hasMixedCheckout(child) {
				return true
			}
		}
	case []any:
		for _, child := range v {
			if hasMixedCheckout(child) {
				return true
			}
		}
	}
	return false
}

func campaignSourceRequested(r *http.Request) bool {
	if r == nil {
		return false
	}
	values := r.Header.Values("X-BTHWANI-Campaign-Source")
	return len(values) == 1 && values[0] == "v1"
}

func hasCampaignSource(value any) bool {
	switch v := value.(type) {
	case map[string]any:
		if _, ok := v["campaignId"]; ok {
			return true
		}
		for _, child := range v {
			if hasCampaignSource(child) {
				return true
			}
		}
	case []any:
		for _, child := range v {
			if hasCampaignSource(child) {
				return true
			}
		}
	}
	return false
}

func allowPinnedCheckout(w http.ResponseWriter, r *http.Request, raw []byte) bool {
	w.Header().Add("Vary", "X-BTHWANI-Mixed-Tender")
	w.Header().Add("Vary", "X-BTHWANI-Delivery-Pin")
	w.Header().Add("Vary", "X-BTHWANI-Measured-Quantity")
	w.Header().Add("Vary", "X-BTHWANI-Campaign-Source")
	var value any
	if json.Unmarshal(raw, &value) != nil {
		httpapi.WriteError(w, 503)
		return false
	}
	if hasMixedCheckout(value) && !mixedTenderRequested(r) {
		httpapi.WriteError(w, 409)
		return false
	}
	if hasCampaignSource(value) && !campaignSourceRequested(r) {
		httpapi.WriteError(w, 409)
		return false
	}
	if hasMeasuredQuantity(value) && !measuredQuantityRequested(r) {
		httpapi.WriteError(w, 409)
		return false
	}
	if deliveryPinRequested(r) {
		return true
	}
	if hasDeliveryPin(value) {
		httpapi.WriteError(w, 409)
		return false
	}
	return true
}

func (a Commerce) GetCheckoutAttempt(w http.ResponseWriter, r *http.Request, params httpapi.GetCheckoutAttemptParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.ActiveCheckoutAttempt(r.Context(), commercequeries.ActiveCheckoutAttemptParams{
		Subject:         pgtype.UUID{Bytes: subject, Valid: true},
		IncludeHandover: true,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if bytes.Equal(raw, []byte("null")) {
		httpapi.WriteError(w, 404)
		return
	}
	if !allowPinnedCheckout(w, r, raw) {
		return
	}
	if params.IncludeHandover == nil || !*params.IncludeHandover {
		var reviewed map[string]any
		if json.Unmarshal(raw, &reviewed) != nil || hasMixedCheckout(reviewed) || hasCampaignSource(reviewed) {
			httpapi.WriteError(w, 409)
			return
		}
		// Match the legacy projection after checking whether the full intent can
		// safely be represented by this client.
		var projected map[string]json.RawMessage
		if json.Unmarshal(raw, &projected) != nil || projected == nil {
			httpapi.WriteError(w, 503)
			return
		}
		for _, key := range []string{"handoverMethod", "deliveryDestination", "deliverySource", "pickupSelection", "savedAddressId"} {
			delete(projected, key)
		}
		raw, err = json.Marshal(projected)
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
	}
	input, _, _, ok := decodeCreateOrder(bytes.NewReader(raw))
	if !ok || !validReviewedCheckout(input) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, input)
}

func (a Commerce) ListCheckoutAttempts(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.ListCheckoutAttempts(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	var reviews []json.RawMessage
	if err != nil || json.Unmarshal(raw, &reviews) != nil || reviews == nil || len(reviews) > 20 {
		httpapi.WriteError(w, 503)
		return
	}
	if !allowPinnedCheckout(w, r, raw) {
		return
	}
	result := make([]httpapi.CreateOrderInput, 0, len(reviews))
	for _, review := range reviews {
		input, _, _, ok := decodeCreateOrder(bytes.NewReader(review))
		if !ok || !validReviewedCheckout(input) {
			httpapi.WriteError(w, 503)
			return
		}
		result = append(result, input)
	}
	httpapi.WriteJSON(w, 200, result)
}

func (a Commerce) GetCheckoutJourney(w http.ResponseWriter, r *http.Request, params httpapi.GetCheckoutJourneyParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var key pgtype.UUID
	if params.JourneyId != nil {
		if *params.JourneyId == uuid.Nil {
			httpapi.WriteError(w, 400)
			return
		}
		key = pgtype.UUID{Bytes: *params.JourneyId, Valid: true}
	}
	raw, err := a.queries.ReadCheckoutJourney(r.Context(), commercequeries.ReadCheckoutJourneyParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, JourneyKey: key})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if bytes.Equal(raw, []byte("null")) {
		httpapi.WriteError(w, 404)
		return
	}
	if !allowPinnedCheckout(w, r, raw) {
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func (a Commerce) ListCheckoutJourneys(w http.ResponseWriter, r *http.Request, params httpapi.ListCheckoutJourneysParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	limit := 10
	if params.Limit != nil {
		limit = *params.Limit
	}
	if limit < 1 || limit > 20 {
		httpapi.WriteError(w, 400)
		return
	}
	var before pgtype.UUID
	if params.BeforeJourneyId != nil {
		if *params.BeforeJourneyId == uuid.Nil {
			httpapi.WriteError(w, 400)
			return
		}
		before = pgtype.UUID{Bytes: *params.BeforeJourneyId, Valid: true}
	}
	raw, err := a.queries.ListCheckoutJourneys(r.Context(), commercequeries.ListCheckoutJourneysParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestedLimit: int32(limit), BeforeJourney: before,
	})
	var journeys []json.RawMessage
	if err != nil || json.Unmarshal(raw, &journeys) != nil || journeys == nil || len(journeys) > limit {
		httpapi.WriteError(w, 503)
		return
	}
	if !allowPinnedCheckout(w, r, raw) {
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func (a Commerce) CloseCheckoutAttempt(w http.ResponseWriter, r *http.Request, requestId uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if requestId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	result, err := a.queries.CloseCheckoutAttempt(r.Context(), commercequeries.CloseCheckoutAttemptParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestKey: pgtype.UUID{Bytes: requestId, Valid: true},
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case result == -4:
		httpapi.WriteError(w, 403)
	case result == 0:
		httpapi.WriteError(w, 404)
	case result != 1:
		httpapi.WriteError(w, 503)
	default:
		httpapi.WriteJSON(w, 200, httpapi.CheckoutAttemptClosure{RequestId: requestId})
	}
}
