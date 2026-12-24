package finance

import (
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestStoreCommissionPolicyRejectsInvalidInputBeforeWriting(t *testing.T) {
	q := &evidenceQuery{}
	api := evidenceFinance(q)
	for _, body := range []string{
		`{}`,
		`{"commissionBps":500,"revision":0}`,
		`{"commissionBps":500,"revision":0,"requestId":"00000000-0000-0000-0000-000000000000"}`,
		`{"commissionBps":5001,"revision":0,"requestId":"a1111111-1111-4111-8111-111111111111"}`,
		`{"commissionBps":500,"revision":-1,"requestId":"a1111111-1111-4111-8111-111111111111"}`,
		`{"commissionBps":500,"revision":1.0,"requestId":"a1111111-1111-4111-8111-111111111111"}`,
		`{"commissionBps":500,"revision":0,"revision":1,"requestId":"a1111111-1111-4111-8111-111111111111"}`,
		`{"commissionBps":500,"revision":0,"requestId":"A1111111-1111-4111-8111-111111111111"}`,
	} {
		r := httptest.NewRequest(http.MethodPut, "/operator/stores/7/commission-policy", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		api.SetStoreCommissionPolicy(w, r, 7)
		if w.Code != 400 || q.calls != 0 {
			t.Fatalf("invalid request reached Finance write: status %d calls %d", w.Code, q.calls)
		}
	}
}

func TestStoreCommissionPolicyReadsOnlyValidScopedReceipts(t *testing.T) {
	for _, tc := range []struct {
		name, data string
		err        error
		want       int
	}{
		{"accepted", `{"storeId":7,"storeName":"Store","commissionBps":500,"revision":1,"canManage":true}`, nil, 200},
		{"denied", "403", nil, 403},
		{"stale", "409", nil, 409},
		{"missing", "404", nil, 404},
		{"wrong store", `{"storeId":8,"storeName":"Store","commissionBps":500,"revision":1,"canManage":true}`, nil, 503},
		{"wrong amount", `{"storeId":7,"storeName":"Store","commissionBps":600,"revision":1,"canManage":true}`, nil, 503},
		{"wrong revision", `{"storeId":7,"storeName":"Store","commissionBps":500,"revision":3,"canManage":true}`, nil, 503},
		{"no authority", `{"storeId":7,"storeName":"Store","commissionBps":500,"revision":1,"canManage":false}`, nil, 503},
		{"unavailable", "", errors.New("database unavailable"), 503},
	} {
		t.Run(tc.name, func(t *testing.T) {
			q := &evidenceQuery{data: tc.data, err: tc.err}
			api := evidenceFinance(q)
			r := httptest.NewRequest(http.MethodPut, "/operator/stores/7/commission-policy",
				strings.NewReader(`{"commissionBps":500,"revision":0,"requestId":"a1111111-1111-4111-8111-111111111111"}`))
			r.Header.Set("Content-Type", "application/json")
			w := httptest.NewRecorder()
			api.SetStoreCommissionPolicy(w, r, 7)
			if w.Code != tc.want || q.calls != 1 {
				t.Fatalf("got status %d calls %d, want %d", w.Code, q.calls, tc.want)
			}
		})
	}
}

func TestStoreCommissionPolicyListRejectsDuplicateStores(t *testing.T) {
	q := &evidenceQuery{data: `[{"storeId":7,"storeName":"Store","commissionBps":500,"revision":0,"canManage":false},{"storeId":7,"storeName":"Store","commissionBps":500,"revision":0,"canManage":true}]`}
	api := evidenceFinance(q)
	w := httptest.NewRecorder()
	api.ListOperatorStoreCommissionPolicies(w, httptest.NewRequest(http.MethodGet, "/operator/commission-policies", nil))
	if w.Code != 503 {
		t.Fatalf("ambiguous Store policies returned status %d", w.Code)
	}
}

func TestStoreCommissionReadsRespectCurrentOperatorAuthority(t *testing.T) {
	for _, name := range []string{"legacy", "policy"} {
		t.Run(name, func(t *testing.T) {
			q := &evidenceQuery{data: "403"}
			api := evidenceFinance(q)
			read := api.ListOperatorStoreCommissionPolicies
			if name == "legacy" {
				read = api.ListOperatorStoreCommissions
			}
			w := httptest.NewRecorder()
			read(w, httptest.NewRequest(http.MethodGet, "/operator/commissions", nil))
			if w.Code != 403 || q.calls != 1 {
				t.Fatalf("revoked authority returned %d after %d queries", w.Code, q.calls)
			}
		})
	}
}

func TestLegacyStoreCommissionReadPreservesItsShape(t *testing.T) {
	q := &evidenceQuery{data: `[{"storeId":7,"storeName":"Store","commissionBps":500,"revision":1,"canManage":true}]`}
	w := httptest.NewRecorder()
	evidenceFinance(q).ListOperatorStoreCommissions(w, httptest.NewRequest(http.MethodGet, "/operator/commissions", nil))
	if w.Code != 200 || q.calls != 1 || strings.Contains(w.Body.String(), "revision") ||
		strings.Contains(w.Body.String(), "canManage") || !strings.Contains(w.Body.String(), `"commissionBps":500`) {
		t.Fatalf("legacy response changed: %d %s", w.Code, w.Body.String())
	}
}
