package mobility

import (
	"net/http"
	"net/http/httptest"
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
