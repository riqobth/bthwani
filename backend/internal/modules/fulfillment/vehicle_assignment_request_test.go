package fulfillment

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestActivateVehicleAssignmentRejectsInvalidBodiesBeforeWriting(t *testing.T) {
	authorized := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("11111111-1111-4111-8111-111111111111"), true
	}
	// The absent query store makes any attempted write fail the test.
	module := Fulfillment{requireOperator: authorized}
	const valid = `{"requestId":"22222222-2222-4222-8222-222222222222","revision":1}`
	for _, tc := range []struct {
		name, body, mediaType string
	}{
		{"malformed suffix", valid + " garbage", "application/json"},
		{"second object", valid + " {}", "application/json"},
		{"duplicate revision", strings.TrimSuffix(valid, "}") + `,"Revision":2}`, "application/json"},
		{"wrong media type", valid, "text/plain"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			r := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tc.body))
			r.Header.Set("Content-Type", tc.mediaType)
			w := httptest.NewRecorder()
			module.ActivateVehicleAssignment(w, r)
			if w.Code != http.StatusBadRequest {
				t.Fatalf("status = %d, want 400", w.Code)
			}
		})
	}
}
