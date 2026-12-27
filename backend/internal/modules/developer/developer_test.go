package developer

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestGenerateAndVerifyCredential(t *testing.T) {
	token, cred, err := GenerateCredential([]string{"orders:read", "orders:read", "webhooks:write"})
	if err != nil {
		t.Fatalf("GenerateCredential failed: %v", err)
	}
	if !strings.HasPrefix(token, cred.KeyPrefix+"_") {
		t.Fatalf("expected token %q to start with prefix %q_", token, cred.KeyPrefix)
	}
	if len(cred.Scopes) != 2 {
		t.Fatalf("expected deduplicated 2 scopes, got %v", cred.Scopes)
	}
	if !VerifySecret(token, cred.SecretHash) {
		t.Fatal("expected VerifySecret to accept generated token")
	}
	if VerifySecret(token+"x", cred.SecretHash) {
		t.Fatal("expected VerifySecret to reject tampered token")
	}
	if VerifySecret(token, "short") {
		t.Fatal("expected VerifySecret to reject short hash")
	}
	if !HasScope(cred.Scopes, "orders:read") || HasScope(cred.Scopes, "orders:write") {
		t.Fatal("unexpected HasScope behavior")
	}
	if HasScope(cred.Scopes, "BAD:SCOPE") {
		t.Fatal("expected invalid scope rejected")
	}
	if _, _, err := GenerateCredential(nil); !errors.Is(err, ErrInvalidScope) {
		t.Fatalf("expected ErrInvalidScope for empty scopes, got %v", err)
	}
	if _, _, err := GenerateCredential([]string{"invalid"}); !errors.Is(err, ErrInvalidScope) {
		t.Fatalf("expected ErrInvalidScope for malformed scope, got %v", err)
	}
}

func TestValidateWebhookDestinationSSRF(t *testing.T) {
	rejected := []string{
		"http://example.com/hook",
		"https://localhost/hook",
		"https://sub.localhost/hook",
		"https://127.0.0.1/hook",
		"https://10.0.0.1/hook",
		"https://169.254.169.254/latest/meta-data",
		"https://[::1]/hook",
		"https://user:pass@example.com/hook",
		"https:///missing-host",
	}
	for _, raw := range rejected {
		t.Run("reject_"+raw, func(t *testing.T) {
			if _, err := ValidateWebhookDestination(raw, false); !errors.Is(err, ErrInvalidDestination) {
				t.Fatalf("expected ErrInvalidDestination for %q, got %v", raw, err)
			}
		})
	}
	if _, err := ValidateWebhookDestination("https://hooks.example.com/events", false); err != nil {
		t.Fatalf("expected valid https destination accepted, got %v", err)
	}
	if _, err := ValidateWebhookDestination("http://127.0.0.1:8080/hook", false); !errors.Is(err, ErrInvalidDestination) {
		t.Fatal("expected loopback http rejected when allowLoopbackHTTP=false")
	}
	if _, err := ValidateWebhookDestination("http://127.0.0.1:8080/hook", true); err != nil {
		t.Fatalf("expected loopback http accepted when allowLoopbackHTTP=true, got %v", err)
	}
}

func TestWebhookSignVerifyAndRedact(t *testing.T) {
	now := time.Unix(1700000000, 0).UTC()
	body := []byte(`{"event":"order.created"}`)
	sig, ts, err := SignWebhook("secret-key", "evt-1", now, body)
	if err != nil {
		t.Fatalf("SignWebhook failed: %v", err)
	}
	if err := VerifyWebhookSignature("secret-key", "evt-1", ts, sig, body, now, 5*time.Minute); err != nil {
		t.Fatalf("VerifyWebhookSignature failed: %v", err)
	}
	if err := VerifyWebhookSignature("secret-key", "evt-1", ts, sig, []byte(`{"tampered":true}`), now, 5*time.Minute); !errors.Is(err, ErrInvalidSignature) {
		t.Fatalf("expected ErrInvalidSignature for modified body, got %v", err)
	}
	if err := VerifyWebhookSignature("secret-key", "evt-1", ts, sig, body, now.Add(10*time.Minute), 5*time.Minute); !errors.Is(err, ErrInvalidTimestamp) {
		t.Fatalf("expected ErrInvalidTimestamp for expired timestamp, got %v", err)
	}
	if err := VerifyWebhookSignature("secret-key", "", ts, sig, body, now, 5*time.Minute); !errors.Is(err, ErrMissingEventID) {
		t.Fatalf("expected ErrMissingEventID, got %v", err)
	}

	if d, ok := NextRetryDelay(1); !ok || d != time.Minute {
		t.Fatalf("expected 1m delay for attempt 1, got (%v, %v)", d, ok)
	}
	if d, ok := NextRetryDelay(4); !ok || d != 8*time.Minute {
		t.Fatalf("expected 8m delay for attempt 4, got (%v, %v)", d, ok)
	}
	if _, ok := NextRetryDelay(MaxDeliveryAttempts); ok {
		t.Fatal("expected no retry after MaxDeliveryAttempts")
	}

	if got := RedactDiagnostic("Bearer secret123"); got != "[redacted]" {
		t.Fatalf("expected redacted diagnostic, got %q", got)
	}
	if got := RedactDiagnostic("upstream timeout"); got != "upstream timeout" {
		t.Fatalf("expected safe diagnostic preserved, got %q", got)
	}
}

func TestDeliverWebhook(t *testing.T) {
	now := time.Now().UTC().Truncate(time.Second)
	body := []byte(`{"hello":"world"}`)
	secret := "test-signing-secret"
	var gotSig, gotTS, gotEvent string
	redirectHit := false

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/ok":
			gotSig = r.Header.Get(SignatureHeader)
			gotTS = r.Header.Get(TimestampHeader)
			gotEvent = r.Header.Get(EventIDHeader)
			w.WriteHeader(http.StatusOK)
		case "/redirect":
			http.Redirect(w, r, "/target", http.StatusFound)
		case "/target":
			redirectHit = true
			w.WriteHeader(http.StatusOK)
		case "/fail":
			w.WriteHeader(http.StatusInternalServerError)
		}
	}))
	defer srv.Close()

	res, err := DeliverWebhook(context.Background(), srv.URL+"/ok", secret, "evt-ok", 1, body, now, true)
	if err != nil || res.Status != DeliveryDelivered {
		t.Fatalf("expected delivered, got (%+v, %v)", res, err)
	}
	if err := VerifyWebhookSignature(secret, gotEvent, gotTS, gotSig, body, now, time.Minute); err != nil {
		t.Fatalf("received webhook signature did not verify: %v", err)
	}

	res, _ = DeliverWebhook(context.Background(), srv.URL+"/redirect", secret, "evt-r", 1, body, now, true)
	if redirectHit || res.Status == DeliveryDelivered {
		t.Fatalf("expected redirect not followed, hit=%v res=%+v", redirectHit, res)
	}

	res, _ = DeliverWebhook(context.Background(), srv.URL+"/fail", secret, "evt-f", 1, body, now, true)
	if res.NextRetryAt == nil {
		t.Fatalf("expected retry scheduled on 500, got %+v", res)
	}

	big := make([]byte, MaxWebhookPayloadBytes+1)
	res, err = DeliverWebhook(context.Background(), srv.URL+"/ok", secret, "evt-big", 1, big, now, true)
	if err == nil || res.Status != DeliveryFailed {
		t.Fatalf("expected oversized payload rejected, got (%+v, %v)", res, err)
	}
}
