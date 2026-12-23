package finance

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestInspectedWalletRefundRejectsInvalidCommands(t *testing.T) {
	subject := uuid.MustParse("12345678-1234-4234-8234-123456789012")
	a := Finance{requireOperator: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return subject, true }}
	version := strings.Repeat("a", 64)
	for _, body := range []string{
		`{}`,
		`{"requestId":"00000000-0000-0000-0000-000000000000","version":"` + version + `","reason":"full_return_verified"}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","version":"bad","reason":"full_return_verified"}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","version":"` + version + `","reason":"other"}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","version":"` + version + `","reason":"full_return_verified","amountMinor":"1"}`,
	} {
		r := httptest.NewRequest(http.MethodPut, "/", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		a.RecordInspectedWalletRefund(w, r, 1, 2)
		if w.Code != http.StatusBadRequest {
			t.Fatalf("got %d for %s", w.Code, body)
		}
	}
}
