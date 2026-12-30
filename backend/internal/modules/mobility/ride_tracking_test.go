package mobility

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/riqobth/bthwani/backend/internal/modules/mobility/internal/queries"
)

type unavailableRideDB struct{ queries.DBTX }
type unavailableRideRow struct{}

func (unavailableRideRow) Scan(...any) error { return errors.New("test database unavailable") }
func (unavailableRideDB) QueryRow(context.Context, string, ...any) pgx.Row {
	return unavailableRideRow{}
}

func TestRideOptionalNullFieldsReachStorage(t *testing.T) {
	app := Mobility{queries: queries.New(unavailableRideDB{}), requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("11111111-1111-4111-8111-111111111111"), true
	}}
	for _, test := range []struct {
		body   string
		call   func(http.ResponseWriter, *http.Request)
		status int
	}{
		{`{"pickupLatitude":15,"pickupLongitude":44,"dropoffLatitude":16,"dropoffLongitude":45,"intermediateLatitude":null,"intermediateLongitude":null}`, app.EstimateRideFare, 503},
		{`{"pickupLatitude":15,"pickupLongitude":44,"dropoffLatitude":16,"dropoffLongitude":45,"intermediateLatitude":null,"intermediateLongitude":44}`, app.EstimateRideFare, 400},
		{`{"action":"create","expectedVersion":0,"token":"` + strings.Repeat("a", 64) + `","rideRevision":1,"pickupAddress":"A","dropoffAddress":"B","intermediateAddress":null}`, func(w http.ResponseWriter, r *http.Request) { app.ChangeCustomerPassengerRideTracking(w, r, 1) }, 503},
		{`{"action":"revoke","expectedVersion":0,"intermediateAddress":null}`, func(w http.ResponseWriter, r *http.Request) { app.ChangeCustomerPassengerRideTracking(w, r, 1) }, 400},
	} {
		r := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(test.body))
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		test.call(w, r)
		if w.Code != test.status {
			t.Fatalf("status %d, want %d for %s", w.Code, test.status, test.body)
		}
	}
}

func TestRideTrackingLimiter(t *testing.T) {
	limit := rideTrackingLimiter{tokens: 200}
	now := time.Now()
	for i := 0; i < 200; i++ {
		if !limit.allow(now) {
			t.Fatal("early limit")
		}
	}
	if limit.allow(now) || !limit.allow(now.Add(10*time.Millisecond)) || limit.allow(now.Add(10*time.Millisecond)) {
		t.Fatal("limit or refill failed")
	}
}

func TestRideTrackingRejectsInvalidCommandsBeforeStorage(t *testing.T) {
	app := Mobility{requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("11111111-1111-4111-8111-111111111111"), true
	}}
	for _, body := range []string{
		`{"action":"create","expectedVersion":0,"token":"bad","rideRevision":1,"pickupAddress":"A","dropoffAddress":"B"}`,
		`{"action":"revoke","expectedVersion":0,"token":null}`,
		`{"action":"revoke","expectedVersion":0,"expectedVersion":1}`,
		`{"action":"create","expectedVersion":0,"token":"` + strings.Repeat("a", 64) + `","rideRevision":1,"pickupAddress":"A","dropoffAddress":""}`,
	} {
		r := httptest.NewRequest(http.MethodPut, "/", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		app.ChangeCustomerPassengerRideTracking(w, r, 1)
		if w.Code != 400 {
			t.Fatalf("status %d, want 400", w.Code)
		}
	}
	r := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(`{"token":"bad"}`))
	r.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	app.ReadPublicPassengerRideTracking(w, r)
	if w.Code != 400 || w.Header().Get("Cache-Control") != "no-store" || w.Header().Get("Referrer-Policy") != "no-referrer" {
		t.Fatal("invalid public token or response headers")
	}
}

func TestRideTrackingRequiresAuthentication(t *testing.T) {
	app := Mobility{requireLinkedSubject: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
		w.WriteHeader(http.StatusUnauthorized)
		return uuid.Nil, false
	}}
	for _, call := range []func(http.ResponseWriter, *http.Request, int64){app.GetCustomerPassengerRideTracking, app.ChangeCustomerPassengerRideTracking} {
		w := httptest.NewRecorder()
		call(w, httptest.NewRequest(http.MethodGet, "/", nil), 1)
		if w.Code != 401 {
			t.Fatal("unauthenticated request accepted")
		}
	}
}

func TestRideCoordinatesAtRequestBoundary(t *testing.T) {
	app := Mobility{queries: queries.New(unavailableRideDB{}), requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("11111111-1111-4111-8111-111111111111"), true
	}}
	const ride = `{"requestId":"22222222-2222-4222-8222-222222222222","pickupAreaId":1,"dropoffAreaId":2,"pickupAddress":"A","dropoffAddress":"B","vehicleClass":"economy","pickupLatitude":0,"pickupLongitude":0,"dropoffLatitude":0,"dropoffLongitude":0,"intermediateStop":{"areaId":3,"address":"C"%s}}`
	const destination = `{"action":"request","id":"33333333-3333-4333-8333-333333333333","revision":1,"destination":{"areaId":3,"address":"C"%s}}`
	for _, endpoint := range []struct {
		name string
		body string
		call func(http.ResponseWriter, *http.Request)
	}{
		{"stop", ride, app.RequestRide},
		{"destination", destination, func(w http.ResponseWriter, r *http.Request) { app.ChangeRideDestination(w, r, 1) }},
	} {
		for _, coordinates := range []struct {
			fields string
			status int
		}{
			{"", 400},
			{`,"latitude":null,"longitude":null`, 400},
			{`,"latitude":0,"longitude":null`, 400},
			{`,"latitude":0,"longitude":0`, 503},
		} {
			t.Run(endpoint.name+coordinates.fields, func(t *testing.T) {
				body := strings.Replace(endpoint.body, "%s", coordinates.fields, 1)
				r := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(body))
				r.Header.Set("Content-Type", "application/json")
				w := httptest.NewRecorder()
				endpoint.call(w, r)
				if w.Code != coordinates.status {
					t.Fatalf("status %d, want %d for %s", w.Code, coordinates.status, body)
				}
			})
		}
	}
}
