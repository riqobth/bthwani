package identity

import (
	"strings"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDecodeAdmissionInputs(t *testing.T) {
	for _, valid := range []httpapi.SetMerchantStateInputState{
		httpapi.SetMerchantStateInputStatePending,
		httpapi.SetMerchantStateInputStateActive,
		httpapi.SetMerchantStateInputStateSuspended,
	} {
		got, ok := decodeSetMerchantState(strings.NewReader(`{"state":"` + string(valid) + `"}`))
		if !ok || got.State != valid {
			t.Fatalf("valid merchant state %q rejected", valid)
		}
	}
	for _, raw := range []string{
		`{}`,
		`{"state":"deleted"}`,
		`{"state":true}`,
		`{"state":"active","extra":"1"}`,
	} {
		if _, ok := decodeSetMerchantState(strings.NewReader(raw)); ok {
			t.Errorf("invalid merchant state accepted: %s", raw)
		}
	}

	for _, active := range []bool{true, false} {
		raw := `{"active":true}`
		if !active {
			raw = `{"active":false}`
		}
		got, ok := httpapi.DecodeSetCaptainStateInput(strings.NewReader(raw))
		if !ok || got.Active != active {
			t.Fatalf("valid captain state %v rejected", active)
		}
	}
	for _, raw := range []string{
		`{}`,
		`{"active":"true"}`,
		`{"active":1}`,
		`{"active":true,"extra":1}`,
	} {
		if _, ok := httpapi.DecodeSetCaptainStateInput(strings.NewReader(raw)); ok {
			t.Errorf("invalid captain state accepted: %s", raw)
		}
	}
}
