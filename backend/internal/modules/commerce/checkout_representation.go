package commerce

import (
	"encoding/json"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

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
