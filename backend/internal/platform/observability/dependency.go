package observability

import (
	"context"
	"errors"
	"net/http"
	"time"

	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric"
)

type Dependency string

const (
	IdentityProvider Dependency = "identity"
	PaymentProvider  Dependency = "payments"
	WebhookProvider  Dependency = "webhook"
)

// DoDependency preserves the caller's client and records time through response
// headers. URLs, credentials and response bodies are never recorded.
func DoDependency(client *http.Client, req *http.Request, dependency Dependency) (*http.Response, error) {
	metrics, _ := req.Context().Value(metricsKey{}).(*Metrics)
	switch dependency {
	case IdentityProvider, PaymentProvider, WebhookProvider:
	default:
		metrics = nil
	}
	if metrics == nil {
		return client.Do(req)
	}
	start := time.Now()
	response, err := client.Do(req)
	outcome := "success"
	switch {
	case errors.Is(err, context.DeadlineExceeded):
		outcome = "timeout"
	case errors.Is(err, context.Canceled):
		outcome = "cancelled"
	case err != nil || response.StatusCode >= 400:
		outcome = "error"
	}
	metrics.dependencyDuration.Record(req.Context(), time.Since(start).Seconds(), metric.WithAttributes(
		attribute.String("dependency", string(dependency)), attribute.String("outcome", outcome)))
	return response, err
}
