package shopping

import (
	"bytes"
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
)

func TestQuoteTotalMinor(t *testing.T) {
	now := time.Now().UTC().Add(time.Hour)
	valid := Quote{
		Revision:               1,
		Currency:               "YER",
		ProductMinor:           1000,
		InternationalShipMinor: 250,
		DutiesFeesMinor:        150,
		LocalDeliveryMinor:     100,
		ExpiresAt:              now,
	}
	total, err := valid.TotalMinor()
	if err != nil || total != 1500 {
		t.Fatalf("expected (1500, nil), got (%d, %v)", total, err)
	}

	cases := []struct {
		name string
		q    Quote
		want error
	}{
		{"lowercase currency", Quote{Revision: 1, Currency: "yer", ProductMinor: 10, ExpiresAt: now}, ErrCurrencyMismatch},
		{"short currency", Quote{Revision: 1, Currency: "YE", ProductMinor: 10, ExpiresAt: now}, ErrCurrencyMismatch},
		{"zero revision", Quote{Revision: 0, Currency: "USD", ProductMinor: 10, ExpiresAt: now}, ErrInvalidQuote},
		{"zero product", Quote{Revision: 1, Currency: "USD", ProductMinor: 0, ExpiresAt: now}, ErrInvalidQuote},
		{"negative ship", Quote{Revision: 1, Currency: "USD", ProductMinor: 10, InternationalShipMinor: -1, ExpiresAt: now}, ErrInvalidQuote},
		{"zero expiry", Quote{Revision: 1, Currency: "USD", ProductMinor: 10}, ErrInvalidQuote},
		{"overflow max safe int", Quote{Revision: 1, Currency: "USD", ProductMinor: 9007199254740991, LocalDeliveryMinor: 1, ExpiresAt: now}, ErrInvalidQuote},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if _, err := tc.q.TotalMinor(); !errors.Is(err, tc.want) {
				t.Fatalf("expected %v, got %v", tc.want, err)
			}
		})
	}
}

func TestValidateCreation(t *testing.T) {
	got, err := validateCreation("  https://example.com/item?id=1  ", "size L", 2)
	if err != nil || got != "https://example.com/item?id=1" {
		t.Fatalf("expected trimmed URL, got (%q, %v)", got, err)
	}

	for _, tc := range []struct {
		name string
		url  string
		opts string
		qty  int64
	}{
		{"javascript scheme", "javascript:alert(1)", "", 1},
		{"userinfo present", "https://user:pass@example.com/x", "", 1},
		{"empty host", "https:///path", "", 1},
		{"zero quantity", "https://example.com/x", "", 0},
		{"too long options", "https://example.com/x", strings.Repeat("a", 501), 1},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if _, err := validateCreation(tc.url, tc.opts, tc.qty); !errors.Is(err, ErrInvalidRequest) {
				t.Fatalf("expected ErrInvalidRequest, got %v", err)
			}
		})
	}
}

type stubCancelWriter struct {
	Writer
	err error
}

func (s stubCancelWriter) CancelRequest(context.Context, uuid.UUID, int64, int64) (int64, error) {
	return 0, s.err
}

func TestHandleCancelRequestErrorMapping(t *testing.T) {
	subject := uuid.New()
	auth := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return subject, true }

	cases := []struct {
		name string
		err  error
		want int
	}{
		{"ErrConflict", ErrConflict, http.StatusConflict},
		{"PT409", &pgconn.PgError{Code: "PT409"}, http.StatusConflict},
		{"40001", &pgconn.PgError{Code: "40001"}, http.StatusConflict},
		{"42501", &pgconn.PgError{Code: "42501"}, http.StatusForbidden},
		{"22023", &pgconn.PgError{Code: "22023"}, http.StatusBadRequest},
		{"generic", errors.New("boom"), http.StatusServiceUnavailable},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			h := NewHandler(nil, auth).WithWriter(stubCancelWriter{err: tc.err})
			req := httptest.NewRequest(http.MethodPost, "/shopping/requests/1/cancel", bytes.NewBufferString(`{"revision":1}`))
			rec := httptest.NewRecorder()
			h.HandleCancelRequest(rec, req, 1)
			if rec.Code != tc.want {
				t.Fatalf("expected status %d, got %d", tc.want, rec.Code)
			}
			if got := rec.Header().Get("Cache-Control"); got != "no-store" {
				t.Fatalf("expected Cache-Control no-store, got %q", got)
			}
		})
	}
}
