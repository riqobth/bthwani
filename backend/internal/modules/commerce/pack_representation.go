package commerce

import (
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func packMeasurementRequested(r *http.Request) bool {
	if r == nil {
		return false
	}
	values := r.Header.Values("X-BTHWANI-Pack-Measurement")
	return len(values) == 1 && values[0] == "v1"
}
func deliveryPinRequested(r *http.Request) bool {
	if r == nil {
		return false
	}
	values := r.Header.Values("X-BTHWANI-Delivery-Pin")
	return len(values) == 1 && values[0] == "v1"
}
func measuredQuantityRequested(r *http.Request) bool {
	if r == nil {
		return false
	}
	values := r.Header.Values("X-BTHWANI-Measured-Quantity")
	return len(values) == 1 && values[0] == "v1"
}
func withoutMeasuredOrder(order httpapi.Order) httpapi.Order {
	order.CentralPickup = nil
	if order.Items == nil {
		return order
	}
	order.Items = append([]httpapi.OrderLineItem{}, order.Items...)
	for i := range order.Items {
		order.Items[i].MeasuredQuantity = nil
	}
	return order
}
func withoutPackLines(lines []httpapi.OrderLineItem) []httpapi.OrderLineItem {
	if lines == nil {
		return nil
	}
	result := append([]httpapi.OrderLineItem{}, lines...)
	for i := range result {
		result[i].PackMeasurement = nil
	}
	return result
}
func withoutPackOrder(order httpapi.Order) httpapi.Order {
	order.Items = withoutPackLines(order.Items)
	return order
}
func writePackOrderJSON(w http.ResponseWriter, value any, requests ...*http.Request) {
	w.Header().Add("Vary", "X-BTHWANI-Pack-Measurement")
	w.Header().Add("Vary", "X-BTHWANI-Mixed-Tender")
	if len(requests) == 0 || !mixedTenderRequested(requests[0]) {
		withoutSplit := func(o httpapi.Order) httpapi.Order { o.PaymentSplit = nil; return o }
		switch v := value.(type) {
		case httpapi.Order:
			value = withoutSplit(v)
		case []httpapi.Order:
			rows := make([]httpapi.Order, len(v))
			for i := range v {
				rows[i] = withoutSplit(v[i])
			}
			value = rows
		case httpapi.OrderPage:
			rows := make([]httpapi.Order, len(v.Items))
			for i := range v.Items {
				rows[i] = withoutSplit(v.Items[i])
			}
			v.Items = rows
			value = v
		case httpapi.CheckoutReceipt:
			v.Order = withoutSplit(v.Order)
			value = v
		}
	}
	w.Header().Add("Vary", "X-BTHWANI-Delivery-Pin")
	w.Header().Add("Vary", "X-BTHWANI-Measured-Quantity")
	if len(requests) == 0 || !measuredQuantityRequested(requests[0]) {
		switch v := value.(type) {
		case httpapi.Order:
			value = withoutMeasuredOrder(v)
		case []httpapi.Order:
			rows := make([]httpapi.Order, len(v))
			for i := range v {
				rows[i] = withoutMeasuredOrder(v[i])
			}
			value = rows
		case httpapi.OrderPage:
			rows := make([]httpapi.Order, len(v.Items))
			for i := range v.Items {
				rows[i] = withoutMeasuredOrder(v.Items[i])
			}
			v.Items = rows
			value = v
		case httpapi.CheckoutReceipt:
			v.Order = withoutMeasuredOrder(v.Order)
			value = v
		case httpapi.OperatorOrderItems:
			v.Items = append([]httpapi.OrderLineItem{}, v.Items...)
			for i := range v.Items {
				v.Items[i].MeasuredQuantity = nil
			}
			value = v
		}
	}
	pinRequested := len(requests) > 0 && deliveryPinRequested(requests[0])
	if !pinRequested {
		withoutPin := func(o httpapi.Order) httpapi.Order {
			if o.DeliveryDestination != nil {
				d := *o.DeliveryDestination
				d.Latitude = nil
				d.Longitude = nil
				o.DeliveryDestination = &d
			}
			return o
		}
		switch v := value.(type) {
		case httpapi.Order:
			value = withoutPin(v)
		case []httpapi.Order:
			rows := make([]httpapi.Order, len(v))
			for i := range v {
				rows[i] = withoutPin(v[i])
			}
			value = rows
		case httpapi.OrderPage:
			rows := make([]httpapi.Order, len(v.Items))
			for i := range v.Items {
				rows[i] = withoutPin(v.Items[i])
			}
			v.Items = rows
			value = v
		case httpapi.CheckoutReceipt:
			v.Order = withoutPin(v.Order)
			value = v
		}
	}
	if len(requests) == 0 || !packMeasurementRequested(requests[0]) {
		switch v := value.(type) {
		case httpapi.Order:
			value = withoutPackOrder(v)
		case []httpapi.Order:
			rows := make([]httpapi.Order, len(v))
			for i := range v {
				rows[i] = withoutPackOrder(v[i])
			}
			value = rows
		case httpapi.OrderPage:
			rows := make([]httpapi.Order, len(v.Items))
			for i := range v.Items {
				rows[i] = withoutPackOrder(v.Items[i])
			}
			v.Items = rows
			value = v
		case httpapi.CheckoutReceipt:
			v.Order = withoutPackOrder(v.Order)
			value = v
		case httpapi.OperatorOrderItems:
			v.Items = withoutPackLines(v.Items)
			value = v
		}
	}
	httpapi.WriteJSON(w, 200, value)
}
