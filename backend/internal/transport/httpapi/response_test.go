package httpapi

import (
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
)

func TestPGErrorCode(t *testing.T) {
	if code, ok := PGErrorCode(nil); ok || code != "" {
		t.Fatalf("expected ('', false) for nil, got (%q, %v)", code, ok)
	}
	if code, ok := PGErrorCode(errors.New("plain")); ok || code != "" {
		t.Fatalf("expected ('', false) for plain error, got (%q, %v)", code, ok)
	}
	direct := &pgconn.PgError{Code: "42501"}
	if code, ok := PGErrorCode(direct); !ok || code != "42501" {
		t.Fatalf("expected ('42501', true) for direct PgError, got (%q, %v)", code, ok)
	}
	wrapped := fmt.Errorf("outer: %w", &pgconn.PgError{Code: "PT409"})
	if code, ok := PGErrorCode(wrapped); !ok || code != "PT409" {
		t.Fatalf("expected ('PT409', true) for wrapped PgError, got (%q, %v)", code, ok)
	}
	if got := PGCode(wrapped); got != "PT409" {
		t.Fatalf("expected PGCode 'PT409', got %q", got)
	}
	if got := PGCode(nil); got != "" {
		t.Fatalf("expected PGCode '' for nil, got %q", got)
	}
}

func TestWriteError(t *testing.T) {
	rec := httptest.NewRecorder()
	WriteError(rec, http.StatusForbidden)
	if rec.Code != http.StatusForbidden {
		t.Fatalf("expected status 403, got %d", rec.Code)
	}
	if got := rec.Header().Get("Cache-Control"); got != "no-store" {
		t.Fatalf("expected Cache-Control no-store, got %q", got)
	}
	var body Error
	if err := json.NewDecoder(rec.Body).Decode(&body); err != nil {
		t.Fatalf("decode body: %v", err)
	}
	if body.Code != "forbidden" {
		t.Fatalf("expected code forbidden, got %q", body.Code)
	}
}
