package fulfillment

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestPeakDispatchValidation(t *testing.T) {
	op := uuid.New()
	handler := Fulfillment{
		requireOperator: func(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
			return op, true
		},
	}

	t.Run("candidates rejects invalid order id", func(t *testing.T) {
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/operator/orders/0/peak-dispatch-candidates", nil)
		handler.ListOperatorPeakDispatchCandidates(rec, req, 0)
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})

	t.Run("assign rejects non-operator", func(t *testing.T) {
		denied := Fulfillment{
			requireOperator: func(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
				httpapi.WriteError(w, 403)
				return uuid.Nil, false
			},
		}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/operator/orders/10/peak-assign", strings.NewReader(`{"captainId":2,"revision":"3","reason":"peak load"}`))
		req.Header.Set("Content-Type", "application/json")
		denied.AssignOperatorPeakDelivery(rec, req, 10)
		if rec.Code != 403 {
			t.Fatalf("expected 403, got %d", rec.Code)
		}
	})

	cases := []struct {
		name        string
		id          int64
		contentType string
		body        string
	}{
		{"invalid id", 0, "application/json", `{"captainId":2,"revision":"3","reason":"peak load"}`},
		{"wrong content type", 10, "text/plain", `{"captainId":2,"revision":"3","reason":"peak load"}`},
		{"missing field", 10, "application/json", `{"captainId":2,"revision":"3"}`},
		{"extra field", 10, "application/json", `{"captainId":2,"revision":"3","reason":"peak load","extra":1}`},
		{"short reason", 10, "application/json", `{"captainId":2,"revision":"3","reason":"ab"}`},
		{"control char reason", 10, "application/json", `{"captainId":2,"revision":"3","reason":"peak\nload"}`},
		{"invalid revision", 10, "application/json", `{"captainId":2,"revision":"03","reason":"peak load"}`},
		{"invalid captain id", 10, "application/json", `{"captainId":0,"revision":"3","reason":"peak load"}`},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			req := httptest.NewRequest(http.MethodPost, "/operator/orders/10/peak-assign", strings.NewReader(tc.body))
			req.Header.Set("Content-Type", tc.contentType)
			handler.AssignOperatorPeakDelivery(rec, req, tc.id)
			if rec.Code != 400 {
				t.Fatalf("expected 400, got %d", rec.Code)
			}
		})
	}
}
