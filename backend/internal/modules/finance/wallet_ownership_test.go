package finance

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestWalletOwnershipProviderProof(t *testing.T) {
	const request = "e1111111-1111-4111-8111-111111111111"
	const valid = `{"requestId":"` + request + `","provider":"synthetic-a","walletReference":"e2222222-2222-4222-8222-222222222222","ownerSubject":"e3333333-3333-4333-8333-333333333333","proofId":"e4444444-4444-4444-8444-444444444444","status":"verified","expiresAt":"2026-12-22T03:00:00Z"}`
	for _, tc := range []struct {
		name, body string
		code, want int
	}{
		{"valid", valid, 200, 200},
		{"pending", strings.Replace(valid, "verified", "pending", 1), 200, 409},
		{"failed", strings.Replace(valid, "verified", "failed", 1), 200, 409},
		{"wrong request", strings.Replace(valid, request, "e5555555-5555-4555-8555-555555555555", 1), 200, 503},
		{"nil owner", strings.Replace(valid, "e3333333-3333-4333-8333-333333333333", "00000000-0000-0000-0000-000000000000", 1), 200, 503},
		{"duplicate", strings.Replace(valid, `"status":"verified"`, `"status":"verified","status":"verified"`, 1), 200, 503},
		{"bad expiry", strings.Replace(valid, "2026-12-22T03:00:00Z", "tomorrow", 1), 200, 503},
		{"missing", "", 404, 409}, {"unavailable", "", 500, 503},
	} {
		t.Run(tc.name, func(t *testing.T) {
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.URL.Path != "/ownership/"+request || r.Header.Get("Authorization") != "Bearer secret" {
					t.Error("invalid request")
				}
				w.WriteHeader(tc.code)
				fmt.Fprint(w, tc.body)
			}))
			defer server.Close()
			a := Finance{}
			a.ConfigureSyntheticPaymentProvider(server.URL, "secret", server.Client())
			_, status := a.readWalletOwnershipProof(context.Background(), uuid.MustParse(request))
			if status != tc.want {
				t.Fatalf("got %d want %d", status, tc.want)
			}
		})
	}
}

func TestWalletReviewReason(t *testing.T) {
	for _, value := range []string{"", " ", " reason", "reason\n", "a\x00b", strings.Repeat("أ", 501)} {
		if validWalletReviewReason(value) {
			t.Errorf("accepted %q", value)
		}
	}
	if !validWalletReviewReason(strings.Repeat("أ", 500)) {
		t.Fatal("valid Arabic reason rejected")
	}
}
