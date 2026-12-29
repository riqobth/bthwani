package fulfillment

import (
	"fmt"
	"net/http/httptest"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
)

func TestCaptainOfferError(t *testing.T) {
	for _, tc := range []struct {
		code   string
		status int
	}{
		{"40001", 409}, {"BS002", 409}, {"23514", 503},
	} {
		t.Run(tc.code, func(t *testing.T) {
			w := httptest.NewRecorder()
			writeCaptainOfferError(w, fmt.Errorf("offer: %w", &pgconn.PgError{Code: tc.code}))
			if w.Code != tc.status {
				t.Fatalf("got %d, want %d", w.Code, tc.status)
			}
		})
	}
}
