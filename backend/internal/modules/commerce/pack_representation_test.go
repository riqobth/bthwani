package commerce

import (
	"encoding/json"
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestPackMeasurementRepresentation(t *testing.T) {
	var order httpapi.Order
	if err := json.Unmarshal([]byte(`{"items":[{"itemId":1,"title":"pack","unit":"pack","quantity":2,"unitPriceMinor":3,"lineTotalMinor":6,"packMeasurement":{"kind":"mass","baseAmount":250}}]}`), &order); err != nil {
		t.Fatal(err)
	}
	for _, values := range [][]string{nil, {"v1"}, {"unknown"}, {"v1", "v1"}} {
		r := httptest.NewRequest("GET", "/orders/1", nil)
		for _, v := range values {
			r.Header.Add("X-BTHWANI-Pack-Measurement", v)
		}
		w := httptest.NewRecorder()
		writePackOrderJSON(w, order, r)
		var got httpapi.Order
		if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil {
			t.Fatal(err)
		}
		want := len(values) == 1 && values[0] == "v1"
		if (got.Items[0].PackMeasurement != nil) != want {
			t.Fatalf("unexpected representation for %v", values)
		}
		if w.Header().Get("Vary") != "X-BTHWANI-Pack-Measurement" {
			t.Fatal("missing variation")
		}
		if order.Items[0].PackMeasurement == nil {
			t.Fatal("mutated source")
		}
	}
}

func TestDeliveryPinRepresentation(t *testing.T) {
	lat, lon := 15.3, 44.2
	order := httpapi.Order{DeliveryDestination: &httpapi.OrderDeliveryDestination{Latitude: &lat, Longitude: &lon}}
	for _, values := range [][]string{nil, {"v1"}, {"unknown"}, {"v1", "v1"}} {
		r := httptest.NewRequest("GET", "/orders/1", nil)
		for _, v := range values {
			r.Header.Add("X-BTHWANI-Delivery-Pin", v)
		}
		w := httptest.NewRecorder()
		writePackOrderJSON(w, order, r)
		var got httpapi.Order
		if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil {
			t.Fatal(err)
		}
		want := len(values) == 1 && values[0] == "v1"
		if (got.DeliveryDestination.Latitude != nil) != want || (got.DeliveryDestination.Longitude != nil) != want {
			t.Fatalf("unexpected pin for %v", values)
		}
		if order.DeliveryDestination.Latitude == nil {
			t.Fatal("source mutated")
		}
	}
}

func TestPinnedCheckoutRequiresCapableReader(t *testing.T) {
	for _, tc := range []struct {
		body, header string
		status       int
	}{
		{`{"deliveryDestination":{"address":"a"}}`, "", 200},
		{`{"deliveryDestination":{"latitude":0,"longitude":0}}`, "", 409},
		{`[{"review":{"deliveryDestination":{"latitude":0,"longitude":0}}}]`, "v1", 200},
		{`{"savedAddressId":1}`, "", 409},
		{`{"savedAddressId":1}`, "v1", 200},
		{`invalid`, "", 503},
	} {
		r := httptest.NewRequest("GET", "/orders/checkout-attempt", nil)
		if tc.header != "" {
			r.Header.Set("X-BTHWANI-Delivery-Pin", tc.header)
		}
		w := httptest.NewRecorder()
		allowed := allowPinnedCheckout(w, r, []byte(tc.body))
		if tc.status == 200 && !allowed || tc.status != 200 && (allowed || w.Code != tc.status) {
			t.Fatalf("unexpected result for %s", tc.body)
		}
	}
}
