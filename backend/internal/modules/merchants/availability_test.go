package merchants

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDecodeSetStoreAvailability(t *testing.T) {
	validPause := `{"acceptingOrders":false,"pauseReason":"جرد المخزون","revision":"1"}`
	got, rev, ok := decodeSetStoreAvailability(strings.NewReader(validPause))
	if !ok || rev != 1 || got.AcceptingOrders || got.PauseReason != "جرد المخزون" || got.Revision != "1" {
		t.Fatalf("unexpected pause decode result: ok=%v rev=%d got=%+v", ok, rev, got)
	}

	validOpen := `{"acceptingOrders":true,"pauseReason":"","revision":"2"}`
	got, rev, ok = decodeSetStoreAvailability(strings.NewReader(validOpen))
	if !ok || rev != 2 || !got.AcceptingOrders || got.PauseReason != "" {
		t.Fatalf("unexpected open decode result: ok=%v rev=%d got=%+v", ok, rev, got)
	}

	cases := []struct {
		name string
		body string
	}{
		{"reason when accepting", `{"acceptingOrders":true,"pauseReason":"مغلق","revision":"1"}`},
		{"leading space in reason", `{"acceptingOrders":false,"pauseReason":" مغلق","revision":"1"}`},
		{"trailing space in reason", `{"acceptingOrders":false,"pauseReason":"مغلق ","revision":"1"}`},
		{"control char in reason", `{"acceptingOrders":false,"pauseReason":"مغلق\nالآن","revision":"1"}`},
		{"too long reason", `{"acceptingOrders":false,"pauseReason":"` + strings.Repeat("أ", 201) + `","revision":"1"}`},
		{"non-boolean acceptingOrders", `{"acceptingOrders":"false","pauseReason":"","revision":"1"}`},
		{"zero revision", `{"acceptingOrders":false,"pauseReason":"","revision":"0"}`},
		{"leading zero revision", `{"acceptingOrders":false,"pauseReason":"","revision":"01"}`},
		{"numeric revision", `{"acceptingOrders":false,"pauseReason":"","revision":1}`},
		{"extra field", `{"acceptingOrders":false,"pauseReason":"","revision":"1","extra":1}`},
		{"missing field", `{"acceptingOrders":false,"revision":"1"}`},
	}
	for _, tc := range cases {
		if _, _, ok := decodeSetStoreAvailability(strings.NewReader(tc.body)); ok {
			t.Errorf("%s: expected decode failure, got ok=true", tc.name)
		}
	}
}

func TestStoreAvailabilityHandlerGuards(t *testing.T) {
	subject := uuid.MustParse("11111111-1111-4111-8111-111111111111")

	unauth := Merchants{
		requireSubject: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, http.StatusUnauthorized)
			return uuid.Nil, false
		},
	}
	w := httptest.NewRecorder()
	unauth.GetStoreAvailability(w, httptest.NewRequest(http.MethodGet, "/stores/1/availability", nil), 1)
	if w.Code != http.StatusUnauthorized {
		t.Fatalf("GetStoreAvailability unauthenticated status = %d, want 401", w.Code)
	}
	w = httptest.NewRecorder()
	unauth.SetStoreAvailability(w, httptest.NewRequest(http.MethodPut, "/stores/1/availability", nil), 1)
	if w.Code != http.StatusUnauthorized {
		t.Fatalf("SetStoreAvailability unauthenticated status = %d, want 401", w.Code)
	}

	unlinked := Merchants{
		requireSubject: func(_ http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			return subject, true
		},
		requireLinkedPersonID: func(w http.ResponseWriter, _ *http.Request, _ uuid.UUID) (int64, bool) {
			httpapi.WriteError(w, http.StatusForbidden)
			return 0, false
		},
	}

	for _, badID := range []int64{0, 9007199254740992} {
		w = httptest.NewRecorder()
		unlinked.GetStoreAvailability(w, httptest.NewRequest(http.MethodGet, "/stores/0/availability", nil), badID)
		if w.Code != http.StatusBadRequest {
			t.Fatalf("GetStoreAvailability badID %d status = %d, want 400", badID, w.Code)
		}
		w = httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPut, "/stores/0/availability", strings.NewReader(`{"acceptingOrders":false,"pauseReason":"","revision":"1"}`))
		req.Header.Set("Content-Type", "application/json")
		unlinked.SetStoreAvailability(w, req, badID)
		if w.Code != http.StatusBadRequest {
			t.Fatalf("SetStoreAvailability badID %d status = %d, want 400", badID, w.Code)
		}
	}

	w = httptest.NewRecorder()
	unlinked.SetStoreAvailability(w, httptest.NewRequest(http.MethodPut, "/stores/1/availability", strings.NewReader(`{}`)), 1)
	if w.Code != http.StatusBadRequest {
		t.Fatalf("SetStoreAvailability missing content-type status = %d, want 400", w.Code)
	}

	w = httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodPut, "/stores/1/availability", strings.NewReader(`{"acceptingOrders":true,"pauseReason":"bad","revision":"1"}`))
	req.Header.Set("Content-Type", "application/json")
	unlinked.SetStoreAvailability(w, req, 1)
	if w.Code != http.StatusBadRequest {
		t.Fatalf("SetStoreAvailability invalid body status = %d, want 400", w.Code)
	}

	w = httptest.NewRecorder()
	unlinked.GetStoreAvailability(w, httptest.NewRequest(http.MethodGet, "/stores/1/availability", nil), 1)
	if w.Code != http.StatusForbidden {
		t.Fatalf("GetStoreAvailability unlinked status = %d, want 403", w.Code)
	}

	w = httptest.NewRecorder()
	req = httptest.NewRequest(http.MethodPut, "/stores/1/availability", strings.NewReader(`{"acceptingOrders":false,"pauseReason":"جرد","revision":"1"}`))
	req.Header.Set("Content-Type", "application/json")
	unlinked.SetStoreAvailability(w, req, 1)
	if w.Code != http.StatusForbidden {
		t.Fatalf("SetStoreAvailability unlinked status = %d, want 403", w.Code)
	}
}
