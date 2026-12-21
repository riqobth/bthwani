package fulfillment

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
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
