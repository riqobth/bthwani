package commerce

import (
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestCustomerCashRepresentations(t *testing.T) {
	for _, tc := range []struct {
		values []string
		caps   paymentCapabilities
	}{
		{nil, paymentCapabilities{}},
		{[]string{"cash-custody-v1"}, paymentCapabilities{custody: true}},
		{[]string{"cash-coverage-v1"}, paymentCapabilities{custody: true, cashDue: true}},
		{[]string{"unknown"}, paymentCapabilities{}},
		{[]string{"cash-coverage-v1", "cash-coverage-v1"}, paymentCapabilities{}},
		{[]string{"cash-coverage-v1, unknown"}, paymentCapabilities{}},
	} {
		r := httptest.NewRequest("GET", "/orders/1", nil)
		for _, value := range tc.values {
			r.Header.Add("X-BTHWANI-Order-Payment", value)
		}
		if got := customerPaymentCapabilities(r); got != tc.caps {
			t.Errorf("%v: %v", tc.values, got)
		}
		for _, status := range []string{"cash_collected", "cash_handed_over", "cash_due", "unpaid", "held", "released", "settled", "not_required"} {
			want := status
			if (status == "cash_collected" || status == "cash_handed_over") && !tc.caps.custody || status == "cash_due" && !tc.caps.cashDue {
				want = "unpaid"
			}
			if got := customerPaymentStatus(status, tc.caps); got != httpapi.OrderPaymentStatus(want) {
				t.Errorf("%v %s: %s", tc.values, status, got)
			}
		}
	}
	w := httptest.NewRecorder()
	writeCustomerOrderJSON(w, "fixture")
	if w.Header().Get("Vary") != "X-BTHWANI-Order-Payment" {
		t.Error("missing representation variation")
	}
}
