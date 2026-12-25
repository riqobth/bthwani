package finance

import (
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestDecodeOrderPayReviewedTerms(t *testing.T) {
	const id = "11111111-1111-4111-8111-111111111111"
	valid := []string{
		`{"requestId":"` + id + `"}`,
		`{"requestId":"` + id + `","terms":{"revision":"9223372036854775807","totalMinor":9007199254740991,"currency":"YER"}}`,
	}
	for _, raw := range valid {
		if _, ok := decodeOrderPay(strings.NewReader(raw)); !ok {
			t.Errorf("valid request rejected: %s", raw)
		}
	}
	for _, raw := range []string{
		`{}`, `{"requestId":"00000000-0000-0000-0000-000000000000"}`,
		`{"requestId":"` + id + `","requestId":"` + id + `"}`,
		`{"requestId":"` + id + `","terms":null}`,
		`{"requestId":"` + id + `","terms":{"revision":"1","revision":"2","totalMinor":1,"currency":"YER"}}`,
		`{"requestId":"` + id + `","terms":{"revision":"01","totalMinor":1,"currency":"YER"}}`,
		`{"requestId":"` + id + `","terms":{"revision":"9223372036854775808","totalMinor":1,"currency":"YER"}}`,
		`{"requestId":"` + id + `","terms":{"revision":"1","totalMinor":1.0,"currency":"YER"}}`,
		`{"requestId":"` + id + `","terms":{"revision":"1","totalMinor":9007199254740992,"currency":"YER"}}`,
		`{"requestId":"` + id + `","terms":{"revision":"1","totalMinor":1,"currency":"yer"}}`,
		`{"requestId":"` + id + `","terms":{"revision":"1","totalMinor":1}}`,
		`{"requestId":"` + id + `","terms":{"revision":"1","totalMinor":1,"currency":"YER","extra":1}}`,
		`{"requestId":"` + id + `","terms":{"revision":"1","totalMinor":1,"currency":"YER"}}{}`,
	} {
		if _, ok := decodeOrderPay(strings.NewReader(raw)); ok {
			t.Errorf("invalid request accepted: %s", raw)
		}
	}
}

func TestDecodeOrderPaymentAttempt(t *testing.T) {
	id := uuid.MustParse("11111111-1111-4111-8111-111111111111")
	const prefix = `{"orderId":7,"requestId":"11111111-1111-4111-8111-111111111111",`
	const terms = `"terms":{"revision":"3","totalMinor":125,"currency":"YER"},`
	for _, suffix := range []string{
		`"state":"absent","terms":null,"holdEntryId":null,"releaseEntryId":null,"settlementEntryId":null}`,
		`"state":"held",` + terms + `"holdEntryId":11,"releaseEntryId":null,"settlementEntryId":null}`,
		`"state":"released",` + terms + `"holdEntryId":11,"releaseEntryId":12,"settlementEntryId":null}`,
		`"state":"settled",` + terms + `"holdEntryId":11,"releaseEntryId":null,"settlementEntryId":12}`,
	} {
		if _, ok := decodeOrderPaymentAttempt([]byte(prefix+suffix), 7, id); !ok {
			t.Errorf("valid attempt rejected: %s", suffix)
		}
	}
	for _, suffix := range []string{
		`"state":"absent"}`,
		`"state":"held",` + terms + `"holdEntryId":11,"releaseEntryId":12,"settlementEntryId":null}`,
		`"state":"released",` + terms + `"holdEntryId":11,"releaseEntryId":11,"settlementEntryId":null}`,
		`"state":"settled",` + terms + `"holdEntryId":11,"releaseEntryId":null,"settlementEntryId":null}`,
		`"state":"held","terms":{"revision":"3","totalMinor":125,"currency":"YER","extra":1},"holdEntryId":11,"releaseEntryId":null,"settlementEntryId":null}`,
	} {
		if _, ok := decodeOrderPaymentAttempt([]byte(prefix+suffix), 7, id); ok {
			t.Errorf("invalid attempt accepted: %s", suffix)
		}
	}
	if _, ok := decodeOrderPaymentAttempt([]byte(prefix+`"state":"absent","terms":null,"holdEntryId":null,"releaseEntryId":null,"settlementEntryId":null}`), 8, id); ok {
		t.Error("foreign order accepted")
	}
}
