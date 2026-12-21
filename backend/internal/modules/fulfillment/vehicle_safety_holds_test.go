package fulfillment

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestVehicleSafetyHoldsAuthAndValidation(t *testing.T) {
	deny := func(status int) func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, status)
			return uuid.Nil, false
		}
	}
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("90501000-0000-4000-8000-000000000001"), true
	}

	t.Run("captain list requires linked subject", func(t *testing.T) {
		f := Fulfillment{linkedSubject: deny(401)}
		rec := httptest.NewRecorder()
		f.ListCaptainVehicleSafetyHolds(rec, httptest.NewRequest(http.MethodGet, "/captain/vehicle/safety-holds", nil))
		if rec.Code != 401 {
			t.Fatalf("expected 401, got %d", rec.Code)
		}
	})

	t.Run("operator list requires operator", func(t *testing.T) {
		f := Fulfillment{requireOperator: deny(403)}
		rec := httptest.NewRecorder()
		f.ListOperatorVehicleSafetyHolds(rec, httptest.NewRequest(http.MethodGet, "/operator/fleet/vehicle-safety-holds", nil), httpapi.ListOperatorVehicleSafetyHoldsParams{})
		if rec.Code != 403 {
			t.Fatalf("expected 403, got %d", rec.Code)
		}
	})

	t.Run("operator list rejects invalid captain filter", func(t *testing.T) {
		f := Fulfillment{requireOperator: allow}
		bad := int64(0)
		rec := httptest.NewRecorder()
		f.ListOperatorVehicleSafetyHolds(rec, httptest.NewRequest(http.MethodGet, "/operator/fleet/vehicle-safety-holds?captainPersonId=0", nil), httpapi.ListOperatorVehicleSafetyHoldsParams{CaptainPersonId: &bad})
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})

	t.Run("place hold requires reason and return conditions", func(t *testing.T) {
		f := Fulfillment{requireOperator: allow}
		for _, body := range []string{
			`{"requestId":"90500000-0000-4000-8000-000000000010","vehicleRevision":1,"reason":"","returnConditions":"Repair"}`,
			`{"requestId":"90500000-0000-4000-8000-000000000010","vehicleRevision":1,"reason":"Brake fault","returnConditions":"   "}`,
			`{"requestId":"00000000-0000-0000-0000-000000000000","vehicleRevision":1,"reason":"Brake fault","returnConditions":"Repair"}`,
			`{"requestId":"90500000-0000-4000-8000-000000000010","vehicleRevision":0,"reason":"Brake fault","returnConditions":"Repair"}`,
			`{"requestId":"90500000-0000-4000-8000-000000000010","vehicleRevision":1,"reason":"Bad\nline","returnConditions":"Repair"}`,
		} {
			rec := httptest.NewRecorder()
			req := httptest.NewRequest(http.MethodPost, "/operator/fleet/vehicles/1/safety-holds", bytes.NewBufferString(body))
			f.PlaceOperatorVehicleSafetyHold(rec, req, 1)
			if rec.Code != 400 {
				t.Fatalf("body %s: expected 400, got %d", body, rec.Code)
			}
		}
	})

	t.Run("release hold rejects invalid inputs", func(t *testing.T) {
		f := Fulfillment{requireOperator: allow}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/operator/fleet/vehicle-safety-holds/1/release", bytes.NewBufferString(`{"requestId":"90500000-0000-4000-8000-000000000020","vehicleRevision":1,"releaseNote":"  "}`))
		f.ReleaseOperatorVehicleSafetyHold(rec, req, 1)
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
		rec = httptest.NewRecorder()
		req = httptest.NewRequest(http.MethodPost, "/operator/fleet/vehicle-safety-holds/0/release", bytes.NewBufferString(`{"requestId":"90500000-0000-4000-8000-000000000020","vehicleRevision":1,"releaseNote":"Verified"}`))
		f.ReleaseOperatorVehicleSafetyHold(rec, req, 0)
		if rec.Code != 400 {
			t.Fatalf("expected 400 for invalid holdId, got %d", rec.Code)
		}
	})
}

func TestSafetyHoldResponseFailures(t *testing.T) {
	for _, tc := range []struct {
		name string
		raw  []byte
		err  error
		want int
	}{
		{"invalid input", nil, &pgconn.PgError{Code: "22023"}, 400},
		{"revision conflict", nil, &pgconn.PgError{Code: "40001"}, 409},
		{"database unavailable", nil, &pgconn.PgError{Code: "08006"}, 503},
		{"missing hold", nil, nil, 404},
		{"null hold", []byte("null"), nil, 404},
		{"malformed hold", []byte("{"), nil, 503},
		{"valid hold", []byte("{}"), nil, 200},
	} {
		t.Run(tc.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			writeSafetyHold(rec, tc.raw, tc.err)
			if rec.Code != tc.want {
				t.Fatalf("expected %d, got %d", tc.want, rec.Code)
			}
		})
	}
	for _, tc := range []struct {
		raw  []byte
		err  error
		want int
	}{
		{nil, &pgconn.PgError{Code: "08006"}, 503},
		{nil, nil, 404}, {[]byte("null"), nil, 404}, {[]byte("{"), nil, 503}, {[]byte("[]"), nil, 200},
	} {
		rec := httptest.NewRecorder()
		writeSafetyHoldList(rec, tc.raw, tc.err)
		if rec.Code != tc.want {
			t.Fatalf("list %q: expected %d, got %d", tc.raw, tc.want, rec.Code)
		}
	}
}

func TestSafetyHoldTextBoundaries(t *testing.T) {
	for _, value := range []string{"", "bad\nline", string(rune(127)), strings.Repeat("أ", 501)} {
		if validSafetyHoldText(value) {
			t.Fatalf("accepted invalid text %q", value)
		}
	}
	if !validSafetyHoldText(strings.Repeat("أ", 500)) {
		t.Fatal("rejected valid Unicode boundary")
	}
}
