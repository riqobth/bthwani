package finance

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestApproveCaptainPayPolicyRejectsInvalidInput(t *testing.T) {
	a := Finance{requireOperator: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("12345678-1234-4234-8234-123456789012"), true
	}}
	for _, body := range []string{
		`{}`,
		`{"requestId":"00000000-0000-0000-0000-000000000000","currency":"YER","amountMinor":1}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","currency":"yer","amountMinor":1}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","currency":"YER","amountMinor":0}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","currency":"YER","amountMinor":9007199254740992}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","currency":"YER","amountMinor":1,"funding":"merchant"}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","currency":"YER","amountMinor":1,"amountMinor":2}`,
	} {
		t.Run(body, func(t *testing.T) {
			r := httptest.NewRequest(http.MethodPost, "/operator/captain-pay-policies", strings.NewReader(body))
			r.Header.Set("Content-Type", "application/json")
			w := httptest.NewRecorder()
			a.ApproveCaptainPayPolicy(w, r)
			if w.Code != http.StatusBadRequest {
				t.Fatalf("got %d", w.Code)
			}
		})
	}
}
