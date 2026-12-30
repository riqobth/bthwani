package identity

import (
	"encoding/json"
	"testing"
)

func TestVerifiedEmailRequiresCurrentCompletedProviderAddress(t *testing.T) {
	for _, tc := range []struct {
		name    string
		address string
		want    bool
	}{
		{"missing", "null", false},
		{"unverified", `[{"value":"a@example.invalid","via":"email","status":"completed","verified":false}]`, false},
		{"pending", `[{"value":"a@example.invalid","via":"email","status":"sent","verified":true}]`, false},
		{"old address", `[{"value":"b@example.invalid","via":"email","status":"completed","verified":true}]`, false},
		{"wrong channel", `[{"value":"a@example.invalid","via":"sms","status":"completed","verified":true}]`, false},
		{"verified", `[{"value":"a@example.invalid","via":"email","status":"completed","verified":true}]`, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var s session
			raw := `{"identity":{"traits":{"email":"a@example.invalid"},"verifiable_addresses":` + tc.address + `}}`
			if err := json.Unmarshal([]byte(raw), &s); err != nil {
				t.Fatal(err)
			}
			if got := s.hasVerifiedEmail(); got != tc.want {
				t.Fatalf("got %v, want %v", got, tc.want)
			}
		})
	}
}
