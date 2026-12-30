package commerce

import (
	"encoding/json"
	"net/http"
	"sort"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// Canonicalize line ordering, not the reviewed values or original identity.
func checkoutBody(input httpapi.CreateOrderInput) ([]byte, error) {
	input.Items = append([]httpapi.OrderItemInput(nil), input.Items...)
	sort.Slice(input.Items, func(i, j int) bool { return input.Items[i].ItemId < input.Items[j].ItemId })
	return json.Marshal(input)
}

func decodeReviewedCheckout(r *http.Request) (httpapi.CreateOrderInput, []int64, []int32, bool) {
	if !httpapi.ValidJSONContentType(r) {
		return httpapi.CreateOrderInput{}, nil, nil, false
	}
	input, ids, quantities, ok := decodeCreateOrder(r.Body)
	if !ok || !validReviewedCheckout(input) {
		return httpapi.CreateOrderInput{}, nil, nil, false
	}
	return input, ids, quantities, true
}

// Validate the reviewed intent's own arithmetic before persisting it. Current
// availability and price are still revalidated by order creation.
func validReviewedCheckout(input httpapi.CreateOrderInput) bool {
	if len(input.Items) == 0 {
		return false
	}
	currency := input.Items[0].Expected.Currency
	var total int64
	for _, item := range input.Items {
		if item.Expected.Currency != currency || item.Quantity < 1 {
			return false
		}
		if item.Expected.PriceMinor < 0 || item.Expected.PriceMinor > (9007199254740991-total)/int64(item.Quantity) {
			return false
		}
		total += item.Expected.PriceMinor * int64(item.Quantity)
	}
	if input.ExpectedTotalMinor < 0 {
		return false
	}
	if review := input.AutomaticDiscountReview; review != nil {
		if input.CouponCode != nil || review.DiscountMinor < 0 || review.DiscountMinor > total ||
			input.ExpectedTotalMinor != total-review.DiscountMinor ||
			(review.DiscountMinor == 0 && (review.CampaignId != nil || review.Code != nil)) ||
			(review.DiscountMinor > 0 && (review.CampaignId == nil || review.Code == nil)) {
			return false
		}
	} else if (input.CouponCode == nil && input.ExpectedTotalMinor != total) ||
		(input.CouponCode != nil && input.ExpectedTotalMinor > total) {
		return false
	}
	if input.WalletMinor != nil && *input.WalletMinor >= input.ExpectedTotalMinor {
		return false
	}
	if input.HandoverMethod != nil && *input.HandoverMethod == httpapi.HandoverMethodDelivery && input.ExpectedTotalMinor == 0 {
		return false
	}
	if input.HandoverMethod != nil && *input.HandoverMethod == httpapi.HandoverMethodPickup && input.DeliverySource != nil {
		return false
	}
	return true
}
