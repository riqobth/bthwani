package logistics

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestLogisticsAuthAndValidation(t *testing.T) {
	deny := func(status int) func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, status)
			return uuid.Nil, false
		}
	}
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("89941000-0000-4000-8000-000000000001"), true
	}

	t.Run("list customer parcels requires auth", func(t *testing.T) {
		l := Logistics{requireLinkedSubject: deny(401)}
		rec := httptest.NewRecorder()
		l.ListCustomerParcels(rec, httptest.NewRequest(http.MethodGet, "/logistics/parcels", nil))
		if rec.Code != 401 {
			t.Fatalf("expected 401, got %d", rec.Code)
		}
	})

	t.Run("operator list requires operator", func(t *testing.T) {
		l := Logistics{requireOperator: deny(403)}
		rec := httptest.NewRecorder()
		l.ListOperatorParcels(rec, httptest.NewRequest(http.MethodGet, "/operator/logistics/parcels", nil))
		if rec.Code != 403 {
			t.Fatalf("expected 403, got %d", rec.Code)
		}
	})

	t.Run("parcel creation rejects a malformed or zero request ID before storage", func(t *testing.T) {
		for _, id := range []string{"not-a-uuid", uuid.Nil.String()} {
			l := Logistics{requireLinkedSubject: allow}
			rec := httptest.NewRecorder()
			data := `{"pickupAreaId":1,"pickupAddress":"A","dropoffAreaId":2,"dropoffAddress":"B","recipientName":"Test","parcelDescription":"Parcel","requestId":"` + id + `"}`
			l.CreateParcelRequest(rec, httptest.NewRequest(http.MethodPost, "/logistics/parcels", bytes.NewBufferString(data)))
			if rec.Code != 400 {
				t.Fatalf("expected 400, got %d", rec.Code)
			}
		}
	})

	t.Run("quoted status requires quote amount and currency", func(t *testing.T) {
		l := Logistics{requireOperator: allow}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/operator/logistics/parcels/1/status", bytes.NewBufferString(`{"revision":1,"status":"quoted","operatorNote":""}`))
		l.UpdateOperatorParcel(rec, req, 1)
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})
}
