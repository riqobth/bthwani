package mobility

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestMobilityAuthAndValidation(t *testing.T) {
	deny := func(status int) func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, status)
			return uuid.Nil, false
		}
	}

	t.Run("customer rides require auth", func(t *testing.T) {
		m := Mobility{requireLinkedSubject: deny(401)}
		rec := httptest.NewRecorder()
		m.ListCustomerRides(rec, httptest.NewRequest(http.MethodGet, "/mobility/rides", nil))
		if rec.Code != 401 {
			t.Fatalf("expected 401, got %d", rec.Code)
		}
	})

	t.Run("captain rides require auth", func(t *testing.T) {
		m := Mobility{requireLinkedSubject: deny(401)}
		rec := httptest.NewRecorder()
		m.ListCaptainRides(rec, httptest.NewRequest(http.MethodGet, "/captain/rides", nil))
		if rec.Code != 401 {
			t.Fatalf("expected 401, got %d", rec.Code)
		}
	})

	t.Run("operator rides require operator", func(t *testing.T) {
		m := Mobility{requireOperator: deny(403)}
		rec := httptest.NewRecorder()
		m.ListOperatorRides(rec, httptest.NewRequest(http.MethodGet, "/operator/mobility/rides", nil))
		if rec.Code != 403 {
			t.Fatalf("expected 403, got %d", rec.Code)
		}
	})
}

func TestRideCommandsRejectInvalidIntentBeforePersistence(t *testing.T) {
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("88881000-0000-4000-8000-000000000001"), true
	}
	a := Mobility{requireLinkedSubject: allow}
	for _, tc := range []struct {
		name, data string
		call       http.HandlerFunc
	}{
		{"request requires pickup area", `{"pickupAreaId":0,"dropoffAreaId":2,"pickupAddress":"A","dropoffAddress":"B","vehicleClass":"economy"}`, a.RequestRide},
		{"request requires drop-off area", `{"pickupAreaId":1,"dropoffAreaId":0,"pickupAddress":"A","dropoffAddress":"B","vehicleClass":"economy"}`, a.RequestRide},
		{"request requires pickup address", `{"pickupAreaId":1,"dropoffAreaId":2,"pickupAddress":" ","dropoffAddress":"B","vehicleClass":"economy"}`, a.RequestRide},
		{"request requires drop-off address", `{"pickupAreaId":1,"dropoffAreaId":2,"pickupAddress":"A","dropoffAddress":" ","vehicleClass":"economy"}`, a.RequestRide},
		{"request requires supported vehicle", `{"pickupAreaId":1,"dropoffAreaId":2,"pickupAddress":"A","dropoffAddress":"B","vehicleClass":"unknown"}`, a.RequestRide},
		{"request requires payload", "", a.RequestRide},
		{"cancellation requires valid target", `{"revision":2}`, func(w http.ResponseWriter, r *http.Request) { a.CancelCustomerRide(w, r, 0) }},
		{"cancellation requires current revision", `{"revision":0}`, func(w http.ResponseWriter, r *http.Request) { a.CancelCustomerRide(w, r, 7) }},
		{"cancellation rejects bad JSON", "{", func(w http.ResponseWriter, r *http.Request) { a.CancelCustomerRide(w, r, 7) }},
		{"transition requires valid target", `{"revision":2,"action":"accept"}`, func(w http.ResponseWriter, r *http.Request) { a.TransitionCaptainRide(w, r, 0) }},
		{"transition requires supported action", `{"revision":2,"action":"unknown"}`, func(w http.ResponseWriter, r *http.Request) { a.TransitionCaptainRide(w, r, 7) }},
		{"transition rejects bad JSON", "{", func(w http.ResponseWriter, r *http.Request) { a.TransitionCaptainRide(w, r, 7) }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			r := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tc.data))
			if tc.data == "" {
				r.Body = nil
			}
			rec := httptest.NewRecorder()
			tc.call(rec, r)
			if rec.Code != 400 {
				t.Fatalf("expected HTTP 400, got %d: %s", rec.Code, rec.Body)
			}
		})
	}
}
