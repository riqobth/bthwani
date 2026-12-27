package finance

import (
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDecodeOrderSettle(t *testing.T) {
	for _, tc := range []struct {
		body string
		want int32
		ok   bool
	}{
		{`{"commissionBps":0}`, 0, true},
		{`{"commissionBps":250}`, 250, true},
		{`{"commissionBps":5000}`, 5000, true},
		{`{"commissionBps":-1}`, 0, false},
		{`{"commissionBps":5001}`, 0, false},
		{`{"commissionBps":12.5}`, 0, false},
		{`{"commissionBps":"100"}`, 0, false},
		{`{"commissionBps":100,"extra":1}`, 0, false},
	} {
		got, ok := decodeOrderSettle(strings.NewReader(tc.body))
		if ok != tc.ok || got != tc.want {
			t.Fatalf("body %s: expected (%d, %v), got (%d, %v)", tc.body, tc.want, tc.ok, got, ok)
		}
	}
}

func TestValidCommissionPolicy(t *testing.T) {
	valid := httpapi.StoreCommissionPolicy{StoreId: 1, StoreName: "Al Noor", CommissionBps: 500, Revision: 1, CanManage: true}
	if !validCommissionPolicy(valid) {
		t.Fatal("expected valid policy accepted")
	}
	for _, bad := range []httpapi.StoreCommissionPolicy{
		{StoreId: 0, StoreName: "Al Noor", CommissionBps: 500, Revision: 1},
		{StoreId: 1, StoreName: "", CommissionBps: 500, Revision: 1},
		{StoreId: 1, StoreName: "Al Noor", CommissionBps: -1, Revision: 1},
		{StoreId: 1, StoreName: "Al Noor", CommissionBps: 5001, Revision: 1},
		{StoreId: 1, StoreName: "Al Noor", CommissionBps: 500, Revision: -1},
		{StoreId: 1, StoreName: "Al Noor", CommissionBps: 500, Revision: 9007199254740992},
	} {
		if validCommissionPolicy(bad) {
			t.Fatalf("expected invalid policy rejected: %+v", bad)
		}
	}
}

func TestCommissionPolicyResponse(t *testing.T) {
	cases := []struct {
		name string
		raw  string
		err  error
		want int
	}{
		{"db error", "", errors.New("boom"), http.StatusServiceUnavailable},
		{"400", "400", nil, http.StatusBadRequest},
		{"403", "403", nil, http.StatusForbidden},
		{"404", "404", nil, http.StatusNotFound},
		{"409", "409", nil, http.StatusConflict},
		{"valid update", `{"storeId":1,"storeName":"Al Noor","commissionBps":500,"revision":2,"canManage":true}`, nil, http.StatusOK},
		{"mismatched bps", `{"storeId":1,"storeName":"Al Noor","commissionBps":400,"revision":2,"canManage":true}`, nil, http.StatusServiceUnavailable},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			commissionPolicyResponse(rec, []byte(tc.raw), tc.err, 1, 500, 1)
			if rec.Code != tc.want {
				t.Fatalf("expected status %d, got %d", tc.want, rec.Code)
			}
		})
	}
}
