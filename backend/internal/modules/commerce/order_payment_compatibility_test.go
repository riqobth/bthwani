package commerce

import (
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestCustomerCashCustodyRepresentation(t *testing.T) {
	for _, tc := range []struct {
		values []string
		accept bool
	}{
		{nil, false},
		{[]string{"cash-custody-v1"}, true},
		{[]string{"unknown"}, false},
		{[]string{"cash-custody-v1", "cash-custody-v1"}, false},
		{[]string{"cash-custody-v1, unknown"}, false},
	} {
		r := httptest.NewRequest("GET", "/orders/1", nil)
		for _, value := range tc.values {
			r.Header.Add("X-BTHWANI-Order-Payment", value)
		}
		if supportsCashCustody(r) != tc.accept {
			t.Errorf("unexpected capability for %v", tc.values)
		}
	}
	for _, status := range []string{"cash_collected", "cash_handed_over"} {
		if got := customerPaymentStatus(status, false); got != httpapi.OrderPaymentStatusUnpaid {
			t.Errorf("legacy status %q: %s", status, got)
		}
		if got := customerPaymentStatus(status, true); string(got) != status {
			t.Errorf("cash status %q: %s", status, got)
		}
	}
	for _, status := range []string{"unpaid", "held", "released", "settled", "not_required"} {
		for _, enabled := range []bool{false, true} {
			if got := customerPaymentStatus(status, enabled); string(got) != status {
				t.Errorf("changed %q with capability %v: %s", status, enabled, got)
			}
		}
	}
	w := httptest.NewRecorder()
	writeCustomerOrderJSON(w, "fixture")
	if w.Header().Get("Vary") != "X-BTHWANI-Order-Payment" {
		t.Error("missing representation variation")
	}
}
