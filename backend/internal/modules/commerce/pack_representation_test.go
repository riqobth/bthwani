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
