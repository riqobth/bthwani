package finance

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestPayoutProviderChecksTheEntireIntent(t *testing.T) {
	intent := payoutIntent{
		Provider: "synthetic-a", Reference: "11111111-1111-4111-8111-111111111111",
		WalletReference: "22222222-2222-4222-8222-222222222222",
		OwnerSubject:    "33333333-3333-4333-8333-333333333333", AmountMinor: 1250, Currency: "USD",
	}
	for _, tc := range []struct {
		name, method, status string
		amount               int64
		httpStatus, wantCode int
	}{
		{"confirmed", http.MethodGet, "confirmed", 1250, 200, 200},
		{"pending", http.MethodPut, "pending", 1250, 200, 200},
		{"different amount", http.MethodGet, "confirmed", 1251, 200, 503},
		{"unknown status", http.MethodGet, "unknown", 1250, 200, 503},
		{"missing lookup", http.MethodGet, "", 0, 404, 404},
		{"missing dispatch", http.MethodPut, "", 0, 404, 503},
	} {
		t.Run(tc.name, func(t *testing.T) {
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.Method != tc.method || r.URL.Path != "/payouts/"+intent.Reference ||
					r.Header.Get("Authorization") != "Bearer synthetic-test" {
					t.Errorf("unexpected provider request: %s %s", r.Method, r.URL.Path)
				}
				if tc.httpStatus != 200 {
					w.WriteHeader(tc.httpStatus)
					return
				}
				if tc.method == http.MethodPut {
					var sent payoutIntent
					if json.NewDecoder(r.Body).Decode(&sent) != nil || sent != intent {
						t.Error("dispatched intent differs")
					}
				}
				raw, _ := json.Marshal(intent)
				var result map[string]any
				_ = json.Unmarshal(raw, &result)
				result["amountMinor"], result["status"] = tc.amount, tc.status
				_ = json.NewEncoder(w).Encode(result)
			}))
			defer server.Close()
			a := Finance{providerOrigin: server.URL, providerClient: server.Client(), payoutToken: "synthetic-test"}
			status, code := a.payoutProviderRequest(httptest.NewRequest(http.MethodPost, "/", strings.NewReader("")), tc.method, intent)
			if code != tc.wantCode || (code == 200 && status != tc.status) || (code != 200 && status != "") {
				t.Fatalf("status %q, code %d", status, code)
			}
		})
	}
}
