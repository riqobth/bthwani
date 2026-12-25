package developer

import (
	"bytes"
	"context"
	"errors"
	"io"
	"net/http"
	"time"
)

const (
	MaxDeliveryAttempts   = 5
	MaxResponseReadBytes  = 4096
	DefaultDeliveryTimeout = 5 * time.Second
)

type DeliveryStatus string

const (
	DeliveryPending   DeliveryStatus = "pending"
	DeliveryDelivered DeliveryStatus = "delivered"
	DeliveryFailed    DeliveryStatus = "failed"
	DeliveryUnknown   DeliveryStatus = "unknown"
)

// DeliveryResult captures the redacted outcome of a single webhook attempt.
type DeliveryResult struct {
	EventID        string
	Attempt        int
	Status         DeliveryStatus
	HTTPStatus     int
	DiagnosticCode string
	NextRetryAt    *time.Time
}

// NextRetryDelay computes a bounded exponential backoff schedule.
func NextRetryDelay(attempt int) (time.Duration, bool) {
	if attempt < 1 || attempt >= MaxDeliveryAttempts {
		return 0, false
	}
	delay := time.Minute * time.Duration(1<<(attempt-1))
	if delay > 15*time.Minute {
		delay = 15 * time.Minute
	}
	return delay, true
}

// DeliverWebhook sends a single signed webhook event with redirect denial,
// bounded timeout, SSRF validation and redacted diagnostics.
func DeliverWebhook(
	ctx context.Context,
	client *http.Client,
	destinationURL string,
	signingSecret string,
	eventID string,
	attempt int,
	body []byte,
	now time.Time,
	allowLoopbackHTTP bool,
) (DeliveryResult, error) {
	u, err := ValidateWebhookDestination(destinationURL, allowLoopbackHTTP)
	if err != nil {
		return DeliveryResult{EventID: eventID, Attempt: attempt, Status: DeliveryFailed, DiagnosticCode: "invalid_destination"}, err
	}
	sig, ts, err := SignWebhook(signingSecret, eventID, now, body)
	if err != nil {
		return DeliveryResult{EventID: eventID, Attempt: attempt, Status: DeliveryFailed, DiagnosticCode: "signing_failed"}, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, u.String(), bytes.NewReader(body))
	if err != nil {
		return DeliveryResult{EventID: eventID, Attempt: attempt, Status: DeliveryFailed, DiagnosticCode: "request_build_failed"}, err
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set(EventIDHeader, eventID)
	req.Header.Set(TimestampHeader, ts)
	req.Header.Set(SignatureHeader, sig)

	httpClient := http.Client{Timeout: DefaultDeliveryTimeout}
	if client != nil {
		httpClient = *client
	}
	httpClient.CheckRedirect = func(*http.Request, []*http.Request) error {
		return http.ErrUseLastResponse
	}

	resp, err := httpClient.Do(req)
	if err != nil {
		res := DeliveryResult{
			EventID:        eventID,
			Attempt:        attempt,
			Status:         DeliveryUnknown,
			DiagnosticCode: "transport_unknown",
		}
		if errors.Is(err, context.DeadlineExceeded) {
			res.DiagnosticCode = "timeout_unknown"
		}
		if delay, ok := NextRetryDelay(attempt); ok {
			next := now.UTC().Add(delay)
			res.NextRetryAt = &next
		}
		return res, nil
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, MaxResponseReadBytes))

	if resp.StatusCode >= 200 && resp.StatusCode < 300 {
		return DeliveryResult{
			EventID:    eventID,
			Attempt:    attempt,
			Status:     DeliveryDelivered,
			HTTPStatus: resp.StatusCode,
		}, nil
	}
	if resp.StatusCode >= 300 && resp.StatusCode < 400 {
		return DeliveryResult{
			EventID:        eventID,
			Attempt:        attempt,
			Status:         DeliveryFailed,
			HTTPStatus:     resp.StatusCode,
			DiagnosticCode: "redirect_denied",
		}, nil
	}
	res := DeliveryResult{
		EventID:        eventID,
		Attempt:        attempt,
		Status:         DeliveryFailed,
		HTTPStatus:     resp.StatusCode,
		DiagnosticCode: "http_error",
	}
	if resp.StatusCode >= 500 || resp.StatusCode == http.StatusTooManyRequests {
		if delay, ok := NextRetryDelay(attempt); ok {
			next := now.UTC().Add(delay)
			res.NextRetryAt = &next
		}
	}
	return res, nil
}
