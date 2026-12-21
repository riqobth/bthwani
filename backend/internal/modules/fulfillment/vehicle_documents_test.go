package fulfillment

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestCaptainVehicleDocumentsAuthAndValidation(t *testing.T) {
	deny := func(status int) func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, status)
			return uuid.Nil, false
		}
	}
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("89951000-0000-4000-8000-000000000002"), true
	}

	t.Run("list captain documents requires linked subject", func(t *testing.T) {
		f := Fulfillment{linkedSubject: deny(401)}
		rec := httptest.NewRecorder()
		f.ListCaptainVehicleDocuments(rec, httptest.NewRequest(http.MethodGet, "/captain/vehicle/documents", nil))
		if rec.Code != 401 {
			t.Fatalf("expected 401, got %d", rec.Code)
		}
	})

	t.Run("upsert rejects invalid date format", func(t *testing.T) {
		f := Fulfillment{linkedSubject: allow}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPut, "/captain/vehicle/documents",
			bytes.NewBufferString(`{"docType":"driver_license","documentNumber":"LIC-1","expiresOn":"not-a-date","revision":0}`))
		f.UpsertCaptainVehicleDocument(rec, req)
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})

	t.Run("upsert rejects invalid docType", func(t *testing.T) {
		f := Fulfillment{linkedSubject: allow}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPut, "/captain/vehicle/documents",
			bytes.NewBufferString(`{"docType":"passport","documentNumber":"P-1","revision":0}`))
		f.UpsertCaptainVehicleDocument(rec, req)
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})

	t.Run("operator list requires operator role", func(t *testing.T) {
		f := Fulfillment{requireOperator: deny(403)}
		rec := httptest.NewRecorder()
		f.ListOperatorVehicleDocuments(rec, httptest.NewRequest(http.MethodGet, "/operator/fleet/vehicles/documents", nil))
		if rec.Code != 403 {
			t.Fatalf("expected 403, got %d", rec.Code)
		}
	})

	t.Run("operator context requires operator role", func(t *testing.T) {
		f := Fulfillment{requireOperator: deny(403)}
		rec := httptest.NewRecorder()
		f.ListOperatorVehicleDocumentContexts(rec, httptest.NewRequest(http.MethodGet, "/operator/fleet/vehicles/document-reviews", nil))
		if rec.Code != 403 {
			t.Fatalf("expected 403, got %d", rec.Code)
		}
	})

	t.Run("inspection requires an authorized actor", func(t *testing.T) {
		f := Fulfillment{linkedSubject: deny(401), requireOperator: deny(403)}
		rec := httptest.NewRecorder()
		f.ListCaptainVehicleInspections(rec, httptest.NewRequest(http.MethodGet, "/captain/vehicle/inspections", nil), httpapi.ListCaptainVehicleInspectionsParams{})
		if rec.Code != 401 {
			t.Fatalf("expected 401, got %d", rec.Code)
		}
		rec = httptest.NewRecorder()
		f.ListOperatorVehicleInspections(rec, httptest.NewRequest(http.MethodGet, "/operator/fleet/vehicle-inspections", nil), httpapi.ListOperatorVehicleInspectionsParams{})
		if rec.Code != 403 {
			t.Fatalf("expected 403, got %d", rec.Code)
		}
	})

	t.Run("inspection history rejects invalid cursors", func(t *testing.T) {
		f := Fulfillment{linkedSubject: allow, requireOperator: allow}
		for _, before := range []int64{0, -1, 9007199254740992} {
			rec := httptest.NewRecorder()
			f.ListCaptainVehicleInspections(rec, httptest.NewRequest(http.MethodGet, "/", nil), httpapi.ListCaptainVehicleInspectionsParams{Before: &before})
			if rec.Code != 400 {
				t.Fatalf("Captain cursor %d: got %d", before, rec.Code)
			}
			rec = httptest.NewRecorder()
			f.ListOperatorVehicleInspections(rec, httptest.NewRequest(http.MethodGet, "/", nil), httpapi.ListOperatorVehicleInspectionsParams{Before: &before})
			if rec.Code != 400 {
				t.Fatalf("Operator cursor %d: got %d", before, rec.Code)
			}
		}
	})

	t.Run("inspection rejects malformed or incomplete requests", func(t *testing.T) {
		f := Fulfillment{linkedSubject: allow}
		for _, body := range []string{
			`{"requestId":"00000000-0000-0000-0000-000000000000","vehicleRevision":1,"findings":"none","notes":""}`,
			`{"requestId":"92703000-0000-4000-8000-000000000003","vehicleRevision":1,"findings":"reported","notes":""}`,
			`{"requestId":"92703000-0000-4000-8000-000000000003","vehicleRevision":1,"findings":"none","notes":""}{}`,
		} {
			rec := httptest.NewRecorder()
			f.SubmitCaptainVehicleInspection(rec, httptest.NewRequest(http.MethodPost, "/captain/vehicle/inspections", bytes.NewBufferString(body)))
			if rec.Code != 400 {
				t.Fatalf("expected 400, got %d", rec.Code)
			}
		}
	})

	t.Run("reject document requires non-empty note", func(t *testing.T) {
		f := Fulfillment{requireOperator: allow}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/operator/fleet/vehicles/1/documents/review",
			bytes.NewBufferString(`{"docType":"driver_license","revision":1,"state":"rejected","note":"   "}`))
		f.ReviewOperatorVehicleDocument(rec, req, 1)
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})
}
