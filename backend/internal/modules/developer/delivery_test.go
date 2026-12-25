package developer

import (
	"context"
	"io"
	"net/http"
	"net/http/httptest"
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

	res, err := DeliverWebhook(context.Background(), srv.Client(), srv.URL, secret, eventID, 1, payload, now, true)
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

	res, err := DeliverWebhook(context.Background(), redirect.Client(), redirect.URL, "sec", "evt_1", 1, []byte(`{}`), now, true)
	if err != nil || res.Status != DeliveryFailed || res.DiagnosticCode != "redirect_denied" {
		t.Fatalf("expected redirect_denied, got %+v err=%v", res, err)
	}

	flaky := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusServiceUnavailable)
	}))
	defer flaky.Close()

	res, err = DeliverWebhook(context.Background(), flaky.Client(), flaky.URL, "sec", "evt_2", 1, []byte(`{}`), now, true)
	if err != nil || res.Status != DeliveryFailed || res.NextRetryAt == nil {
		t.Fatalf("expected retry scheduled on 503, got %+v err=%v", res, err)
	}

	res, err = DeliverWebhook(context.Background(), flaky.Client(), flaky.URL, "sec", "evt_2", MaxDeliveryAttempts, []byte(`{}`), now, true)
	if err != nil || res.NextRetryAt != nil {
		t.Fatalf("expected retry capped at MaxDeliveryAttempts, got %+v err=%v", res, err)
	}
}

func TestDeliverWebhookUnknownOnTransportError(t *testing.T) {
	now := time.Date(2026, 12, 25, 4, 45, 0, 0, time.UTC)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {}))
	url := srv.URL
	srv.Close()

	res, err := DeliverWebhook(context.Background(), &http.Client{Timeout: time.Second}, url, "sec", "evt_3", 1, []byte(`{}`), now, true)
	if err != nil || res.Status != DeliveryUnknown || res.NextRetryAt == nil {
		t.Fatalf("expected DeliveryUnknown with retry on transport error, got %+v err=%v", res, err)
	}
}
