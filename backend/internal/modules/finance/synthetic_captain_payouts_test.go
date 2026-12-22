package finance

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestCaptainPayoutRejectsInvalidIntentBeforeDatabase(t *testing.T) {
	subject := uuid.MustParse("12345678-1234-4234-8234-123456789012")
	a := Finance{requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return subject, true }}
	for _, body := range []string{
		`{}`,
		`{"requestId":"00000000-0000-0000-0000-000000000000","provider":"synthetic-a","currency":"YER","amountMinor":1,"bindingVersion":0}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","provider":"real","currency":"YER","amountMinor":1,"bindingVersion":0}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","provider":"synthetic-a","currency":"yer","amountMinor":1,"bindingVersion":0}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","provider":"synthetic-a","currency":"YER","amountMinor":0,"bindingVersion":0}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","provider":"synthetic-a","currency":"YER","amountMinor":9007199254740992,"bindingVersion":0}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","provider":"synthetic-a","currency":"YER","amountMinor":1,"bindingVersion":-1}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","provider":"synthetic-a","currency":"YER","amountMinor":1,"bindingVersion":0,"captainId":1}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","provider":"synthetic-a","currency":"YER","amountMinor":1,"amountMinor":2,"bindingVersion":0}`,
	} {
		t.Run(body, func(t *testing.T) {
			r := httptest.NewRequest(http.MethodPost, "/captain/payouts", strings.NewReader(body))
			r.Header.Set("Content-Type", "application/json")
			w := httptest.NewRecorder()
			a.RequestCaptainSyntheticPayout(w, r)
			if w.Code != http.StatusBadRequest {
				t.Fatalf("got %d", w.Code)
			}
		})
	}
}

func TestCaptainPayoutReviewRejectsInvalidIntentBeforeDatabase(t *testing.T) {
	subject := uuid.MustParse("12345678-1234-4234-8234-123456789012")
	a := Finance{requireOperator: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return subject, true }}
	for _, body := range []string{`{}`, `{"decision":"approve","reason":" "}`, `{"decision":"pay","reason":"Verified"}`, `{"decision":"approve","reason":"Verified","extra":true}`} {
		r := httptest.NewRequest(http.MethodPost, "/operator/captain-payouts", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		a.ReviewCaptainSyntheticPayout(w, r, subject)
		if w.Code != http.StatusBadRequest {
			t.Fatalf("%s: got %d", body, w.Code)
		}
	}
}
