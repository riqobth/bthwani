package commerce

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestGetOperatorPlatformAnalyticsAuthAndValidation(t *testing.T) {
	deny := func(status int) func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, status)
			return uuid.Nil, false
		}
	}
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("89994000-0000-4000-8000-000000000001"), true
	}

	t.Run("unauthenticated returns 401", func(t *testing.T) {
		a := Commerce{requireOperator: deny(401)}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/operator/analytics/summary?days=7", nil)
		a.GetOperatorPlatformAnalytics(rec, req, httpapi.GetOperatorPlatformAnalyticsParams{Days: 7})
		if rec.Code != 401 {
			t.Fatalf("expected 401, got %d", rec.Code)
		}
	})

	t.Run("forbidden returns 403", func(t *testing.T) {
		a := Commerce{requireOperator: deny(403)}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/operator/analytics/summary?days=7", nil)
		a.GetOperatorPlatformAnalytics(rec, req, httpapi.GetOperatorPlatformAnalyticsParams{Days: 7})
		if rec.Code != 403 {
			t.Fatalf("expected 403, got %d", rec.Code)
		}
	})

	t.Run("invalid days returns 400", func(t *testing.T) {
		a := Commerce{requireOperator: allow}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/operator/analytics/summary?days=14", nil)
		a.GetOperatorPlatformAnalytics(rec, req, httpapi.GetOperatorPlatformAnalyticsParams{Days: 14})
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})
}
