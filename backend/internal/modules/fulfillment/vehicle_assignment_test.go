package fulfillment

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func newTestFulfillmentAssignment() (Fulfillment, uuid.UUID) {
	subject := uuid.MustParse("00000000-0000-4000-8000-000000031399")
	require := func(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
		return subject, true
	}
	return Fulfillment{
		linkedSubject:   require,
		requireOperator: require,
	}, subject
}

func TestVehicleAssignmentValidation(t *testing.T) {
	f, _ := newTestFulfillmentAssignment()

	cases := []struct {
		name string
		call func(w http.ResponseWriter, r *http.Request)
		body string
		want int
	}{
		{
			name: "submit document rejects mismatched vehicleId and identityRevision",
			body: `{"requestId":"11111111-1111-4111-8111-111111111111","vehicleId":1,"identityRevision":null,"type":"vehicle_registration","number":"ABC","expiresOn":null,"revision":0}`,
			call: func(w http.ResponseWriter, r *http.Request) { f.SubmitCaptainAssignmentDocument(w, r) },
			want: 400,
		},
		{
			name: "submit document rejects invalid date",
			body: `{"requestId":"11111111-1111-4111-8111-111111111111","vehicleId":1,"identityRevision":1,"type":"vehicle_registration","number":"ABC","expiresOn":"2026-99-99","revision":0}`,
			call: func(w http.ResponseWriter, r *http.Request) { f.SubmitCaptainAssignmentDocument(w, r) },
			want: 400,
		},
		{
			name: "review document rejects missing note on rejected decision",
			body: `{"requestId":"11111111-1111-4111-8111-111111111111","revision":1,"decision":"rejected","note":"   "}`,
			call: func(w http.ResponseWriter, r *http.Request) { f.ReviewAssignmentDocument(w, r, 1) },
			want: 400,
		},
		{
			name: "place hold rejects nil requestId",
			body: `{"requestId":"00000000-0000-0000-0000-000000000000","vehicleId":1,"identityRevision":1,"reason":"brakes","returnConditions":"inspect"}`,
			call: func(w http.ResponseWriter, r *http.Request) { f.PlaceRegisteredVehicleHold(w, r) },
			want: 400,
		},
		{
			name: "release hold rejects empty note",
			body: `{"requestId":"11111111-1111-4111-8111-111111111111","revision":1,"note":""}`,
			call: func(w http.ResponseWriter, r *http.Request) { f.ReleaseRegisteredVehicleHold(w, r, 1) },
			want: 400,
		},
		{
			name: "activate rejects revision zero",
			body: `{"requestId":"11111111-1111-4111-8111-111111111111","revision":0}`,
			call: func(w http.ResponseWriter, r *http.Request) { f.ActivateVehicleAssignment(w, r) },
			want: 400,
		},
		{
			name: "publish policy rejects invalid service",
			body: `{"requestId":"11111111-1111-4111-8111-111111111111","version":0,"policy":{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC"}}`,
			call: func(w http.ResponseWriter, r *http.Request) {
				f.PublishVehicleServicePolicy(w, r, httpapi.VehicleServicePolicyService("invalid"))
			},
			want: 400,
		},
		{
			name: "reconcile legacy hold rejects invalid holdId",
			body: `{"requestId":"11111111-1111-4111-8111-111111111111","vehicleId":1,"identityRevision":1,"note":"verified"}`,
			call: func(w http.ResponseWriter, r *http.Request) { f.ReconcileLegacyVehicleHold(w, r, 0) },
			want: 400,
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			req := httptest.NewRequest(http.MethodPost, "/test", bytes.NewBufferString(tc.body))
			tc.call(rec, req)
			if rec.Code != tc.want {
				t.Fatalf("got status %d, want %d (body: %s)", rec.Code, tc.want, rec.Body.String())
			}
		})
	}
}

func TestTransitionDeliveryVehicleBindingValidation(t *testing.T) {
	subject := uuid.MustParse("00000000-0000-4000-8000-000000031366")
	f := Fulfillment{
		subject: func(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
			return subject, true
		},
	}

	cases := []struct {
		name string
		body string
		want int
	}{
		{
			name: "rejects partial vehicle binding",
			body: `{"action":"claim","revision":"2","vehicleId":1}`,
			want: 400,
		},
		{
			name: "rejects vehicle binding on receive",
			body: `{"action":"receive","revision":"2","handoffCode":"abcdef12","vehicleId":1,"selectionRevision":1,"identityRevision":1}`,
			want: 400,
		},
		{
			name: "rejects non-positive selectionRevision",
			body: `{"action":"claim","revision":"2","vehicleId":1,"selectionRevision":0,"identityRevision":1}`,
			want: 400,
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			req := httptest.NewRequest(http.MethodPost, "/orders/10/delivery", bytes.NewBufferString(tc.body))
			req.Header.Set("Content-Type", "application/json")
			f.TransitionDelivery(rec, req, 10)
			if rec.Code != tc.want {
				t.Fatalf("got status %d, want %d (body: %s)", rec.Code, tc.want, rec.Body.String())
			}
		})
	}
}
