package developer

import (
	"strings"
	"testing"
	"time"
)

func TestGenerateAndVerifyCredential(t *testing.T) {
	token, cred, err := GenerateCredential([]string{"orders:read", "orders:read", "webhooks:manage"})
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if !strings.HasPrefix(token, "btw_") {
		t.Fatalf("expected btw_ prefix, got %q", token)
	}
	if !strings.HasPrefix(token, cred.KeyPrefix+"_") {
		t.Fatalf("token prefix mismatch: token=%q prefix=%q", token, cred.KeyPrefix)
	}
	if cred.SecretHash == token {
		t.Fatalf("secret must not be stored in plaintext")
	}
	if len(cred.Scopes) != 2 {
		t.Fatalf("expected deduplicated scopes, got %v", cred.Scopes)
	}
	if !VerifySecret(token, cred.SecretHash) {
		t.Fatalf("expected valid secret verification")
	}
	if VerifySecret(token+"x", cred.SecretHash) {
		t.Fatalf("expected tampered secret rejection")
	}
	if !HasScope(cred.Scopes, "orders:read") || HasScope(cred.Scopes, "finance:write") {
		t.Fatalf("unexpected scope matching result")
	}
}

func TestGenerateCredentialRejectsInvalidScopes(t *testing.T) {
	for _, bad := range [][]string{nil, {}, {"invalid"}, {"Orders:Read"}, {"orders:"}, {":read"}, {"*"}} {
		if _, _, err := GenerateCredential(bad); err == nil {
			t.Fatalf("expected error for invalid scopes %v", bad)
		}
	}
}

func TestValidateWebhookDestination(t *testing.T) {
	allowed := []string{
		"https://hooks.example.com/bthwani",
		"https://api.merchant.example/events",
	}
	for _, u := range allowed {
		if _, err := ValidateWebhookDestination(u, false); err != nil {
			t.Fatalf("expected %q allowed, got %v", u, err)
		}
	}
	denied := []string{
		"",
		"http://hooks.example.com/events",
		"https://user:pass@hooks.example.com/events",
		"https://localhost/events",
		"https://api.localhost/events",
		"https://127.0.0.1/events",
		"https://10.0.0.5/events",
		"https://172.16.0.1/events",
		"https://192.168.1.1/events",
		"https://169.254.169.254/latest/meta-data/",
		"https://[::1]/events",
		"https://0.0.0.0/events",
	}
	for _, u := range denied {
		if _, err := ValidateWebhookDestination(u, false); err == nil {
			t.Fatalf("expected %q denied", u)
		}
	}
	if _, err := ValidateWebhookDestination("http://127.0.0.1:8080/hook", true); err != nil {
		t.Fatalf("expected synthetic loopback allowed when flag is true, got %v", err)
	}
	if _, err := ValidateWebhookDestination("http://10.0.0.5:8080/hook", true); err == nil {
		t.Fatalf("expected private IP denied even in loopback test mode")
	}
}

func TestWebhookSignAndVerify(t *testing.T) {
	now := time.Date(2026, 12, 25, 4, 30, 0, 0, time.UTC)
	body := []byte(`{"event":"order.completed","orderId":42}`)
	sig, ts, err := SignWebhook("test-signing-key", "evt_123", now, body)
	if err != nil {
		t.Fatalf("sign failed: %v", err)
	}
	if err := VerifyWebhookSignature("test-signing-key", "evt_123", ts, sig, body, now.Add(30*time.Second), 5*time.Minute); err != nil {
		t.Fatalf("verify failed: %v", err)
	}
	if err := VerifyWebhookSignature("test-signing-key", "evt_999", ts, sig, body, now, 5*time.Minute); err == nil {
		t.Fatalf("expected mismatched event ID rejection")
	}
	if err := VerifyWebhookSignature("test-signing-key", "evt_123", ts, sig, []byte(`{"tampered":true}`), now, 5*time.Minute); err == nil {
		t.Fatalf("expected tampered body rejection")
	}
	if err := VerifyWebhookSignature("test-signing-key", "evt_123", ts, sig, body, now.Add(10*time.Minute), 5*time.Minute); err == nil {
		t.Fatalf("expected expired timestamp rejection")
	}
}

func TestRedactDiagnostic(t *testing.T) {
	if got := RedactDiagnostic("Authorization: Bearer btw_secret123"); got != "[redacted]" {
		t.Fatalf("expected redaction, got %q", got)
	}
	if got := RedactDiagnostic("upstream timeout"); got != "upstream timeout" {
		t.Fatalf("expected safe message preserved, got %q", got)
	}
	if got := RedactDiagnostic(strings.Repeat("a", 300)); len(got) != 256 {
		t.Fatalf("expected bounded length 256, got %d", len(got))
	}
}
