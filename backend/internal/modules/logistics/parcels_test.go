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

	t.Run("parcel creation rejects invalid payload attributes before storage", func(t *testing.T) {
		for _, extra := range []string{
			`,"itemType":"hazmat"`,
			`,"sizeClass":"huge"`,
			`,"weightGrams":0`,
			`,"weightGrams":500001`,
		} {
			l := Logistics{requireLinkedSubject: allow}
			rec := httptest.NewRecorder()
			data := `{"pickupAreaId":1,"pickupAddress":"A","dropoffAreaId":2,"dropoffAddress":"B","recipientName":"Test","parcelDescription":"Parcel"` + extra + `}`
			l.CreateParcelRequest(rec, httptest.NewRequest(http.MethodPost, "/logistics/parcels", bytes.NewBufferString(data)))
			if rec.Code != 400 {
				t.Fatalf("expected 400 for %s, got %d", extra, rec.Code)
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

	t.Run("list captain parcels requires auth", func(t *testing.T) {
		l := Logistics{requireLinkedSubject: deny(401)}
		rec := httptest.NewRecorder()
		l.ListCaptainParcels(rec, httptest.NewRequest(http.MethodGet, "/captain/parcels", nil))
		if rec.Code != 401 {
			t.Fatalf("expected 401, got %d", rec.Code)
		}
	})

	t.Run("captain transition rejects invalid id, revision, or action before storage", func(t *testing.T) {
		l := Logistics{requireLinkedSubject: allow}
		for _, tc := range []struct {
			name string
			id   int64
			body string
		}{
			{"invalid id", 0, `{"revision":1,"action":"accept"}`},
			{"missing body", 7, ``},
			{"unknown field", 7, `{"revision":1,"action":"accept","extra":true}`},
			{"zero revision", 7, `{"revision":0,"action":"accept"}`},
			{"invalid action", 7, `{"revision":1,"action":"cancel"}`},
		} {
			t.Run(tc.name, func(t *testing.T) {
				rec := httptest.NewRecorder()
				req := httptest.NewRequest(http.MethodPost, "/captain/parcels/7/transition", bytes.NewBufferString(tc.body))
				l.TransitionCaptainParcel(rec, req, tc.id)
				if rec.Code != 400 {
					t.Fatalf("expected 400, got %d", rec.Code)
				}
			})
		}
	})
}

func TestParcelCancellationReturnsOneErrorWithoutWritingStorage(t *testing.T) {
	a := Logistics{requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("88881000-0000-4000-8000-000000000001"), true
	}}
	for _, tc := range []struct {
		name, body string
		id         int64
	}{
		{"missing body", "", 7},
		{"malformed body", "{", 7},
		{"unknown field", `{"revision":1,"unexpected":true}`, 7},
		{"stale revision absent", `{"revision":0}`, 7},
		{"invalid receipt ID", `{"revision":1}`, 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			res := httptest.NewRecorder()
			a.CancelCustomerParcel(res, httptest.NewRequest(http.MethodPost, "/logistics/parcels/7/cancel", bytes.NewBufferString(tc.body)), tc.id)
			want := httptest.NewRecorder()
			httpapi.WriteError(want, http.StatusBadRequest)
			if res.Code != want.Code || res.Body.String() != want.Body.String() {
				t.Fatalf("want one structured HTTP 400; got %d %q", res.Code, res.Body.String())
			}
		})
	}
}
