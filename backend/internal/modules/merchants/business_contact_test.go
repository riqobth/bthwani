package merchants

import (
	"errors"
	"testing"
)

func TestBusinessContactResponseValidation(t *testing.T) {
	valid := []byte(`{"storeId":42,"revision":"1","contactOnly":true,"phone":"+12025550101","whatsapp":null}`)
	validator := func(v storeBusinessContact) bool { return validBusinessContact(v, 42) }
	if _, status := decodeThresholdResponse(valid, nil, businessContactFields, nullableBusinessContactFields, validator); status != 200 {
		t.Fatalf("valid response: %d", status)
	}
	for _, raw := range []string{
		`{"storeId":43,"revision":"1","contactOnly":true,"phone":null,"whatsapp":null}`,
		`{"storeId":42,"revision":"01","contactOnly":true,"phone":null,"whatsapp":null}`,
		`{"storeId":42,"revision":"1","contactOnly":null,"phone":null,"whatsapp":null}`,
		`{"storeId":42,"revision":"1","contactOnly":true,"phone":"+0","whatsapp":null}`,
		`{"storeId":42,"revision":"1","contactOnly":true,"phone":null}`,
		`{"storeId":42,"revision":"1","contactOnly":true,"phone":null,"whatsapp":null,"privatePhone":"+12025550101"}`,
	} {
		if _, status := decodeThresholdResponse([]byte(raw), nil, businessContactFields, nullableBusinessContactFields, validator); status != 503 {
			t.Fatalf("invalid response accepted: %s", raw)
		}
	}
	for _, status := range []int{400, 404, 409} {
		raw := []byte{byte('0' + status/100), byte('0' + status/10%10), byte('0' + status%10)}
		if _, got := decodeThresholdResponse(raw, nil, businessContactFields, nullableBusinessContactFields, validator); got != status {
			t.Fatalf("status %d became %d", status, got)
		}
	}
	if _, status := decodeThresholdResponse(valid, errors.New("database unavailable"), businessContactFields, nullableBusinessContactFields, validator); status != 503 {
		t.Fatalf("database error became %d", status)
	}
}
