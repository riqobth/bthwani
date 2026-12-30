package mobility

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
)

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
