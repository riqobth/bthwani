package logistics

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestReportCaptainParcelExceptionRejectsInvalidInputBeforeStorage(t *testing.T) {
	a := Logistics{requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("97101000-0000-4000-8000-000000000001"), true
	}}
	cases := []struct {
		name string
		body string
	}{
		{"invalid reason", `{"revision":2,"reason":"unknown"}`},
		{"control char note", `{"revision":2,"reason":"other","note":"bad\u0007note"}`},
		{"missing revision", `{"reason":"other"}`},
		{"unknown field", `{"revision":2,"reason":"other","extra":1}`},
		{"empty body", `{}`},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			req := httptest.NewRequest(http.MethodPost, "/captain/parcels/1/exception", strings.NewReader(tc.body))
			req.Header.Set("Content-Type", "application/json")
			rec := httptest.NewRecorder()
			a.ReportCaptainParcelException(rec, req, 1)
			if rec.Code != 400 {
				t.Fatalf("got status %d, want 400", rec.Code)
			}
		})
	}
}

func TestReportCaptainParcelExceptionRequiresIdentity(t *testing.T) {
	a := Logistics{requireLinkedSubject: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
		httpapi.WriteError(w, 401)
		return uuid.Nil, false
	}}
	rec := httptest.NewRecorder()
	a.ReportCaptainParcelException(rec, httptest.NewRequest(http.MethodPost, "/", nil), 1)
	if rec.Code != 401 {
		t.Fatalf("expected 401, got %d", rec.Code)
	}
}

func TestResolveOperatorParcelExceptionRejectsInvalidInputBeforeStorage(t *testing.T) {
	a := Logistics{requireOperator: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("97101000-0000-4000-8000-000000000001"), true
	}}
	cases := []struct {
		name string
		body string
	}{
		{"invalid status", `{"revision":2,"status":"delivered"}`},
		{"control char note", `{"revision":2,"status":"returned","operatorNote":"bad\u0007note"}`},
		{"missing revision", `{"status":"returned"}`},
		{"unknown field", `{"revision":2,"status":"cancelled","extra":1}`},
		{"empty body", `{}`},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			req := httptest.NewRequest(http.MethodPost, "/operator/parcels/1/exception/resolve", strings.NewReader(tc.body))
			req.Header.Set("Content-Type", "application/json")
			rec := httptest.NewRecorder()
			a.ResolveOperatorParcelException(rec, req, 1)
			if rec.Code != 400 {
				t.Fatalf("got status %d, want 400", rec.Code)
			}
		})
	}
}

func TestResolveOperatorParcelExceptionRequiresOperator(t *testing.T) {
	a := Logistics{requireOperator: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
		httpapi.WriteError(w, 403)
		return uuid.Nil, false
	}}
	rec := httptest.NewRecorder()
	a.ResolveOperatorParcelException(rec, httptest.NewRequest(http.MethodPost, "/", nil), 1)
	if rec.Code != 403 {
		t.Fatalf("expected 403, got %d", rec.Code)
	}
}
