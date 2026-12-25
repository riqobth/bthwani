package logistics

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
)

func TestTransitionCaptainParcelVehicleBindingValidation(t *testing.T) {
	subject := uuid.MustParse("00000000-0000-4000-8000-000000031377")
	l := Logistics{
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
			name: "rejects partial binding",
			body: `{"revision":2,"action":"accept","vehicleId":1,"selectionRevision":2}`,
			want: 400,
		},
		{
			name: "rejects zero vehicleId",
			body: `{"revision":2,"action":"accept","vehicleId":0,"selectionRevision":2,"identityRevision":1}`,
			want: 400,
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			req := httptest.NewRequest(http.MethodPost, "/captain/parcels/7/transition", bytes.NewBufferString(tc.body))
			req.Header.Set("Content-Type", "application/json")
			l.TransitionCaptainParcel(rec, req, 7)
			if rec.Code != tc.want {
				t.Fatalf("got status %d, want %d (body: %s)", rec.Code, tc.want, rec.Body.String())
			}
		})
	}
}
