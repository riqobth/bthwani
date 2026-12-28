package finance

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestProviderReconciliationValidation(t *testing.T) {
	op := uuid.New()
	handler := Finance{
		requireOperator: func(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
			return op, true
		},
	}

	t.Run("list rejects invalid limit", func(t *testing.T) {
		lim := 99
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/operator/finance/provider-reconciliation/runs?limit=99", nil)
		handler.ListProviderReconciliationRuns(rec, req, httpapi.ListProviderReconciliationRunsParams{Limit: &lim})
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})

	t.Run("run rejects non-operator", func(t *testing.T) {
		denied := Finance{
			requireOperator: func(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
				httpapi.WriteError(w, 403)
				return uuid.Nil, false
			},
		}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/operator/finance/provider-reconciliation/runs", strings.NewReader(`{"provider":"all"}`))
		req.Header.Set("Content-Type", "application/json")
		denied.RunProviderReconciliation(rec, req)
		if rec.Code != 403 {
			t.Fatalf("expected 403, got %d", rec.Code)
		}
	})

	t.Run("run rejects invalid provider and date", func(t *testing.T) {
		for _, body := range []string{
			`{"provider":"unknown"}`,
			`{"provider":"all","runDate":"28-12-2026"}`,
			`{"provider":"all","extra":true}`,
		} {
			rec := httptest.NewRecorder()
			req := httptest.NewRequest(http.MethodPost, "/operator/finance/provider-reconciliation/runs", strings.NewReader(body))
			req.Header.Set("Content-Type", "application/json")
			handler.RunProviderReconciliation(rec, req)
			if rec.Code != 400 {
				t.Fatalf("expected 400 for %s, got %d", body, rec.Code)
			}
		}
	})

	t.Run("acknowledge rejects invalid id and note", func(t *testing.T) {
		for _, tc := range []struct {
			id   int64
			body string
		}{
			{0, `{"note":"verified with bank"}`},
			{1, `{"note":"ok"}`},
			{1, `{"note":"bad\nnote"}`},
		} {
			rec := httptest.NewRecorder()
			req := httptest.NewRequest(http.MethodPost, "/operator/finance/provider-reconciliation/discrepancies/1/acknowledge", strings.NewReader(tc.body))
			req.Header.Set("Content-Type", "application/json")
			handler.AcknowledgeProviderReconciliationDiscrepancy(rec, req, tc.id)
			if rec.Code != 400 {
				t.Fatalf("expected 400 for %+v, got %d", tc, rec.Code)
			}
		}
	})
}
