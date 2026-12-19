package fulfillment

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestCaptainVehiclesAuthAndValidation(t *testing.T) {
	deny := func(status int) func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, status)
			return uuid.Nil, false
		}
	}
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("89951000-0000-4000-8000-000000000001"), true
	}

	t.Run("get vehicle requires linked subject", func(t *testing.T) {
		f := Fulfillment{linkedSubject: deny(401)}
		rec := httptest.NewRecorder()
		f.GetCaptainVehicle(rec, httptest.NewRequest(http.MethodGet, "/captain/vehicle", nil))
		if rec.Code != 401 {
			t.Fatalf("expected 401, got %d", rec.Code)
		}
	})

	t.Run("operator list requires operator", func(t *testing.T) {
		f := Fulfillment{requireOperator: deny(403)}
		rec := httptest.NewRecorder()
		f.ListOperatorVehicles(rec, httptest.NewRequest(http.MethodGet, "/operator/fleet/vehicles", nil))
		if rec.Code != 403 {
			t.Fatalf("expected 403, got %d", rec.Code)
		}
	})

	t.Run("reject vehicle requires note", func(t *testing.T) {
		f := Fulfillment{requireOperator: allow}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/operator/fleet/vehicles/1/review", bytes.NewBufferString(`{"revision":1,"state":"rejected","note":""}`))
		f.ReviewOperatorVehicle(rec, req, 1)
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})
}
