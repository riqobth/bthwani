package developer

import (
	"bytes"
	"context"
	"errors"
	"github.com/riqobth/bthwani/backend/internal/platform/observability"
	"io"
	"net"
	"net/http"
	"net/netip"
	"time"
)

const (
	MaxDeliveryAttempts    = 5
	MaxResponseReadBytes   = 4096
	MaxWebhookPayloadBytes = 64 << 10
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
	destinationURL string,
	signingSecret string,
	eventID string,
	attempt int,
	body []byte,
	now time.Time,
	allowLoopbackHTTP bool,
) (DeliveryResult, error) {
	if len(body) > MaxWebhookPayloadBytes || attempt < 1 || attempt > MaxDeliveryAttempts {
		return DeliveryResult{EventID: eventID, Attempt: attempt, Status: DeliveryFailed, DiagnosticCode: "invalid_delivery"}, ErrInvalidDestination
	}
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

	// Resolve and connect to the same validated addresses. TLS still verifies
	// the original URL hostname. No environment proxy or redirect is allowed.
	transport := &http.Transport{
		Proxy:                 nil,
		DialContext:           webhookDialContext(allowLoopbackHTTP && u.Scheme == "http" && net.ParseIP(u.Hostname()) != nil && net.ParseIP(u.Hostname()).IsLoopback()),
		TLSHandshakeTimeout:   DefaultDeliveryTimeout,
		ResponseHeaderTimeout: DefaultDeliveryTimeout,
		DisableKeepAlives:     true,
	}
	defer transport.CloseIdleConnections()
	httpClient := http.Client{Transport: transport, Timeout: DefaultDeliveryTimeout,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}

	resp, err := observability.DoDependency(&httpClient, req, observability.WebhookProvider)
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
	response, readErr := io.ReadAll(io.LimitReader(resp.Body, MaxResponseReadBytes+1))
	if readErr != nil {
		result := DeliveryResult{EventID: eventID, Attempt: attempt, Status: DeliveryUnknown, HTTPStatus: resp.StatusCode, DiagnosticCode: "response_unknown"}
		if delay, ok := NextRetryDelay(attempt); ok {
			next := now.UTC().Add(delay)
			result.NextRetryAt = &next
		}
		return result, nil
	}
	if len(response) > MaxResponseReadBytes {
		return DeliveryResult{EventID: eventID, Attempt: attempt, Status: DeliveryFailed, HTTPStatus: resp.StatusCode, DiagnosticCode: "response_too_large"}, nil
	}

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

// webhookDialContext never resolves a hostname again after validating its IPs.
func webhookDialContext(allowLoopback bool) func(context.Context, string, string) (net.Conn, error) {
	return func(ctx context.Context, network, address string) (net.Conn, error) {
		host, port, err := net.SplitHostPort(address)
		if err != nil {
			return nil, ErrInvalidDestination
		}
		addresses, err := net.DefaultResolver.LookupNetIP(ctx, "ip", host)
		if err != nil || len(addresses) == 0 {
			return nil, ErrInvalidDestination
		}
		if err := validateWebhookIPs(addresses, allowLoopback); err != nil {
			return nil, err
		}
		dialer := net.Dialer{Timeout: DefaultDeliveryTimeout}
		for _, ip := range addresses {
			conn, dialErr := dialer.DialContext(ctx, network, net.JoinHostPort(ip.Unmap().String(), port))
			if dialErr == nil {
				return conn, nil
			}
			err = dialErr
		}
		return nil, err
	}
}

func validateWebhookIPs(addresses []netip.Addr, allowLoopback bool) error {
	if len(addresses) == 0 {
		return ErrInvalidDestination
	}
	for _, addr := range addresses {
		addr = addr.Unmap()
		if allowLoopback && addr.IsLoopback() {
			continue
		}
		if isDisallowedIP(net.IP(addr.AsSlice())) {
			return ErrInvalidDestination
		}
	}
	return nil
}
