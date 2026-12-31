package observability

import (
	"context"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric"
)

type queryStartKey struct{}
type jobKey struct{}

type Job string

const (
	OfferAlerts            Job = "offer_alerts"
	StoreMarketing         Job = "store_marketing"
	OrderAttention         Job = "order_attention"
	ProviderReconciliation Job = "provider_reconciliation"
	WebhookDelivery        Job = "webhook_delivery"
)

// WithJob adds a bounded attribution to database work performed by a runner.
func WithJob(ctx context.Context, job Job) context.Context {
	switch job {
	case OfferAlerts, StoreMarketing, OrderAttention, ProviderReconciliation, WebhookDelivery:
		return context.WithValue(ctx, jobKey{}, job)
	default:
		return ctx
	}
}

// TraceQueryStart deliberately ignores SQL and arguments. Only duration and a
// bounded outcome are recorded, including for background work.
func (h *Metrics) TraceQueryStart(ctx context.Context, _ *pgx.Conn, _ pgx.TraceQueryStartData) context.Context {
	return context.WithValue(ctx, queryStartKey{}, time.Now())
}

func (h *Metrics) TraceQueryEnd(ctx context.Context, _ *pgx.Conn, data pgx.TraceQueryEndData) {
	start, ok := ctx.Value(queryStartKey{}).(time.Time)
	if !ok {
		return
	}
	outcome := "success"
	var pgErr *pgconn.PgError
	switch {
	case errors.Is(data.Err, context.DeadlineExceeded):
		outcome = "timeout"
	case errors.Is(data.Err, context.Canceled):
		outcome = "cancelled"
	case errors.As(data.Err, &pgErr) && pgErr.Code == "57014":
		outcome = "cancelled"
	case data.Err != nil:
		outcome = "error"
	}
	labels := []attribute.KeyValue{attribute.String("outcome", outcome)}
	if job, ok := ctx.Value(jobKey{}).(Job); ok {
		labels = append(labels, attribute.String("job", string(job)))
	}
	h.queryDuration.Record(ctx, time.Since(start).Seconds(), metric.WithAttributes(labels...))
}
