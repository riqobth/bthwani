package mobility

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
)

func TestTransitionCaptainRideVehicleBindingValidation(t *testing.T) {
	subject := uuid.MustParse("00000000-0000-4000-8000-000000031388")
	m := Mobility{
		requireLinkedSubject: func(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
			return subject, true
		},
	}

	cases := []struct {
		name string
		body string
		want int
	}{
		{
			name: "rejects vehicleId without selectionRevision and identityRevision",
			body: `{"revision":2,"action":"accept","vehicleId":1}`,
			want: 400,
		},
		{
			name: "rejects vehicleId and selectionRevision without identityRevision",
			body: `{"revision":2,"action":"accept","vehicleId":1,"selectionRevision":2}`,
			want: 400,
		},
		{
			name: "rejects zero identityRevision",
			body: `{"revision":2,"action":"accept","vehicleId":1,"selectionRevision":2,"identityRevision":0}`,
			want: 400,
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			req := httptest.NewRequest(http.MethodPost, "/captain/rides/7/transition", bytes.NewBufferString(tc.body))
			req.Header.Set("Content-Type", "application/json")
			m.TransitionCaptainRide(rec, req, 7)
			if rec.Code != tc.want {
				t.Fatalf("got status %d, want %d (body: %s)", rec.Code, tc.want, rec.Body.String())
			}
		})
	}
}
