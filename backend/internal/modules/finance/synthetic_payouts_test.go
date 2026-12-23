package finance

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestPayoutProviderEvidence(t *testing.T) {
	intent := payoutIntent{
		Provider: "synthetic-a", Reference: "11111111-1111-4111-8111-111111111111",
		WalletReference: "22222222-2222-4222-8222-222222222222",
		OwnerSubject:    "33333333-3333-4333-8333-333333333333", AmountMinor: 100, Currency: "YER",
	}
	for _, tc := range []struct {
		name     string
		method   string
		response any
		status   int
		want     string
		wantCode int
	}{
		{"missing lookup", "GET", nil, 404, "", 404},
		{"pending", "PUT", map[string]any{"provider": intent.Provider, "reference": intent.Reference, "walletReference": intent.WalletReference,
			"ownerSubject": intent.OwnerSubject, "amountMinor": intent.AmountMinor, "currency": intent.Currency, "status": "pending"}, 200, "pending", 200},
		{"changed amount", "GET", map[string]any{"provider": intent.Provider, "reference": intent.Reference, "walletReference": intent.WalletReference,
			"ownerSubject": intent.OwnerSubject, "amountMinor": 101, "currency": intent.Currency, "status": "confirmed"}, 200, "", 503},
		{"unknown status", "GET", map[string]any{"provider": intent.Provider, "reference": intent.Reference, "walletReference": intent.WalletReference,
			"ownerSubject": intent.OwnerSubject, "amountMinor": intent.AmountMinor, "currency": intent.Currency, "status": "unknown"}, 200, "", 503},
		{"extra field", "GET", map[string]any{"provider": intent.Provider, "reference": intent.Reference, "walletReference": intent.WalletReference,
			"ownerSubject": intent.OwnerSubject, "amountMinor": intent.AmountMinor, "currency": intent.Currency, "status": "confirmed", "extra": true}, 200, "", 503},
		{"unavailable", "GET", nil, 500, "", 503},
	} {
		t.Run(tc.name, func(t *testing.T) {
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.Method != tc.method || r.URL.Path != "/payouts/"+intent.Reference || r.Header.Get("Authorization") != "Bearer payout-secret" {
					t.Error("unexpected provider request")
				}
				if r.Method == "PUT" {
					var sent payoutIntent
					if json.NewDecoder(r.Body).Decode(&sent) != nil || sent != intent {
						t.Error("incorrect payout intent")
					}
				}
				w.WriteHeader(tc.status)
				if tc.response != nil {
					_ = json.NewEncoder(w).Encode(tc.response)
				}
			}))
			defer server.Close()
			a := Finance{providerOrigin: server.URL, providerClient: server.Client(), payoutToken: "payout-secret"}
			status, code := a.payoutProviderRequest(httptest.NewRequest("POST", "/", nil), tc.method, intent)
			if status != tc.want || code != tc.wantCode {
				t.Fatalf("got %q %d, want %q %d", status, code, tc.want, tc.wantCode)
			}
		})
	}
}
