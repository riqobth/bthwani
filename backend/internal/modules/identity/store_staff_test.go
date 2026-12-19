package identity

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestStoreStaffUnauthenticatedReturns401(t *testing.T) {
	a := Identity{}
	for _, tc := range []struct {
		name string
		call func(http.ResponseWriter, *http.Request)
	}{
		{"list", func(w http.ResponseWriter, r *http.Request) { a.ListStoreStaff(w, r, 1) }},
		{"grant", func(w http.ResponseWriter, r *http.Request) { a.GrantStoreStaff(w, r, 1) }},
		{"revoke", func(w http.ResponseWriter, r *http.Request) { a.RevokeStoreStaff(w, r, 1, 2) }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			tc.call(rec, httptest.NewRequest(http.MethodGet, "/stores/1/staff", nil))
			if rec.Code != 401 {
				t.Fatalf("expected 401, got %d", rec.Code)
			}
		})
	}
}
