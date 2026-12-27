package logistics

import (
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
)

func TestParcelPolicyChoices(t *testing.T) {
	items, ok := parcelPolicyChoices([]any{"documents", "food"}, parcelPolicyItemTypes, false)
	if !ok || len(items) != 2 || items[0] != "documents" || items[1] != "food" {
		t.Fatalf("expected valid choices, got (%v, %v)", items, ok)
	}
	if _, ok := parcelPolicyChoices([]any{}, parcelPolicyItemTypes, false); ok {
		t.Fatal("expected empty slice rejected when allowEmpty=false")
	}
	if items, ok := parcelPolicyChoices([]any{}, parcelPolicyReturnReasons, true); !ok || len(items) != 0 {
		t.Fatalf("expected empty slice accepted when allowEmpty=true, got (%v, %v)", items, ok)
	}
	if _, ok := parcelPolicyChoices([]any{"food", "food"}, parcelPolicyItemTypes, false); ok {
		t.Fatal("expected duplicate choice rejected")
	}
	if _, ok := parcelPolicyChoices([]any{"unknown"}, parcelPolicyItemTypes, false); ok {
		t.Fatal("expected unknown choice rejected")
	}
}

func TestWriteParcelPolicyResult(t *testing.T) {
	cases := []struct {
		name string
		raw  []byte
		err  error
		want int
	}{
		{"valid json", []byte(`{"version":1}`), nil, http.StatusOK},
		{"invalid json", []byte(`not-json`), nil, http.StatusServiceUnavailable},
		{"42501", nil, &pgconn.PgError{Code: "42501"}, http.StatusForbidden},
		{"22023", nil, &pgconn.PgError{Code: "22023"}, http.StatusBadRequest},
		{"22P02", nil, &pgconn.PgError{Code: "22P02"}, http.StatusBadRequest},
		{"23505", nil, &pgconn.PgError{Code: "23505"}, http.StatusConflict},
		{"40001", nil, &pgconn.PgError{Code: "40001"}, http.StatusConflict},
		{"generic", nil, errors.New("boom"), http.StatusServiceUnavailable},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			writeParcelPolicyResult(rec, tc.raw, tc.err)
			if rec.Code != tc.want {
				t.Fatalf("expected status %d, got %d", tc.want, rec.Code)
			}
		})
	}
}
