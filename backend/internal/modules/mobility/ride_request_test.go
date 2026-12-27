package mobility

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestCancelRideRejectsInvalidBodiesBeforeWriting(t *testing.T) {
	module := Mobility{requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("11111111-1111-4111-8111-111111111111"), true
	}}
	for _, tc := range []struct {
		name, body, mediaType string
	}{
		{"malformed suffix", `{"revision":1} garbage`, "application/json"},
		{"second object", `{"revision":1} {}`, "application/json"},
		{"duplicate revision", `{"revision":1,"revision":2}`, "application/json"},
		{"wrong media type", `{"revision":1}`, "text/plain"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			r := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tc.body))
			r.Header.Set("Content-Type", tc.mediaType)
			w := httptest.NewRecorder()
			module.CancelCustomerRide(w, r, 1)
			if w.Code != http.StatusBadRequest {
				t.Fatalf("status = %d, want 400", w.Code)
			}
		})
	}
}
