package developer

import (
	"context"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"testing"
	"time"
)

func TestDeliverWebhookSuccessAndSignature(t *testing.T) {
	now := time.Date(2026, 12, 25, 4, 45, 0, 0, time.UTC)
	const secret = "synth-signing-secret"
	const eventID = "evt_abc_123"
	payload := []byte(`{"event":"order.completed"}`)

	var verified bool
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		err := VerifyWebhookSignature(
			secret,
			r.Header.Get(EventIDHeader),
			r.Header.Get(TimestampHeader),
			r.Header.Get(SignatureHeader),
			body,
			now,
			5*time.Minute,
		)
		verified = err == nil && r.Header.Get(EventIDHeader) == eventID
		w.WriteHeader(http.StatusOK)
	}))
	defer srv.Close()

	res, err := DeliverWebhook(context.Background(), srv.URL, secret, eventID, 1, payload, now, true)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if res.Status != DeliveryDelivered || res.HTTPStatus != 200 || !verified {
		t.Fatalf("unexpected result: %+v verified=%v", res, verified)
	}
}

func TestDeliverWebhookDeniesRedirectAndRetries503(t *testing.T) {
	now := time.Date(2026, 12, 25, 4, 45, 0, 0, time.UTC)
	redirect := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, "http://127.0.0.1:1/never", http.StatusFound)
	}))
	defer redirect.Close()

	res, err := DeliverWebhook(context.Background(), redirect.URL, "sec", "evt_1", 1, []byte(`{}`), now, true)
	if err != nil || res.Status != DeliveryFailed || res.DiagnosticCode != "redirect_denied" {
		t.Fatalf("expected redirect_denied, got %+v err=%v", res, err)
	}

	flaky := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusServiceUnavailable)
	}))
	defer flaky.Close()

	res, err = DeliverWebhook(context.Background(), flaky.URL, "sec", "evt_2", 1, []byte(`{}`), now, true)
	if err != nil || res.Status != DeliveryFailed || res.NextRetryAt == nil {
		t.Fatalf("expected retry scheduled on 503, got %+v err=%v", res, err)
	}

	res, err = DeliverWebhook(context.Background(), flaky.URL, "sec", "evt_2", MaxDeliveryAttempts, []byte(`{}`), now, true)
	if err != nil || res.NextRetryAt != nil {
		t.Fatalf("expected retry capped at MaxDeliveryAttempts, got %+v err=%v", res, err)
	}
}

func TestDeliverWebhookUnknownOnTransportError(t *testing.T) {
	now := time.Date(2026, 12, 25, 4, 45, 0, 0, time.UTC)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {}))
	url := srv.URL
	srv.Close()

	res, err := DeliverWebhook(context.Background(), url, "sec", "evt_3", 1, []byte(`{}`), now, true)
	if err != nil || res.Status != DeliveryUnknown || res.NextRetryAt == nil {
		t.Fatalf("expected DeliveryUnknown with retry on transport error, got %+v err=%v", res, err)
	}
}

func TestWebhookRejectsUnsafeResolvedAddresses(t *testing.T) {
	for _, addr := range []string{"127.0.0.1", "10.1.2.3", "169.254.169.254", "::ffff:127.0.0.1", "100.64.0.1", "192.0.2.1", "2001:db8::1", "::1"} {
		if !isDisallowedIP(net.ParseIP(addr)) {
			t.Errorf("unsafe address accepted: %s", addr)
		}
	}
	if isDisallowedIP(net.ParseIP("8.8.8.8")) {
		t.Fatal("public address rejected")
	}
}

func TestWebhookRejectsOversizedResponse(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write(make([]byte, MaxResponseReadBytes+1))
	}))
	defer srv.Close()
	result, err := DeliverWebhook(context.Background(), srv.URL, "sec", "evt_size", 1, []byte("{}"), time.Now(), true)
	if err != nil || result.Status != DeliveryFailed || result.DiagnosticCode != "response_too_large" {
		t.Fatalf("unexpected result %+v %v", result, err)
	}
}

func TestWebhookRejectsMixedDNSAnswers(t *testing.T) {
	if validateWebhookIPs([]netip.Addr{netip.MustParseAddr("8.8.8.8"), netip.MustParseAddr("127.0.0.1")}, false) == nil {
		t.Fatal("mixed public and private DNS answers must be denied")
	}
}
