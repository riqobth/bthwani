package observability

import (
	"context"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric"
	"go.opentelemetry.io/otel/trace"
)

type queryStartKey struct{}
type jobKey struct{}
type jobMetricsKey struct{}
type queryTiming struct {
	start time.Time
	span  trace.Span
}

type Job string

const (
	OfferAlerts            Job = "offer_alerts"
	StoreMarketing         Job = "store_marketing"
	OrderAttention         Job = "order_attention"
	ProviderReconciliation Job = "provider_reconciliation"
	WebhookDelivery        Job = "webhook_delivery"
)

// WithJob adds a bounded attribution to database work performed by a runner.
func WithJob(ctx context.Context, job Job, metrics *Metrics) context.Context {
	switch job {
	case OfferAlerts, StoreMarketing, OrderAttention, ProviderReconciliation, WebhookDelivery:
		ctx = context.WithValue(ctx, jobKey{}, job)
		if metrics != nil {
			ctx = context.WithValue(ctx, jobMetricsKey{}, metrics)
		}
		return ctx
	default:
		return ctx
	}
}

// TraceQueryStart deliberately ignores SQL and arguments. Only duration and a
// bounded outcome are recorded, including for background work.
func (h *Metrics) TraceQueryStart(ctx context.Context, _ *pgx.Conn, _ pgx.TraceQueryStartData) context.Context {
	timing := queryTiming{start: time.Now()}
	if trace.SpanFromContext(ctx).IsRecording() {
		ctx, timing.span = h.tracer.Start(ctx, "db.query")
	}
	return context.WithValue(ctx, queryStartKey{}, timing)
}

func (h *Metrics) TraceQueryEnd(ctx context.Context, _ *pgx.Conn, data pgx.TraceQueryEndData) {
	timing, ok := ctx.Value(queryStartKey{}).(queryTiming)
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
	if timing.span != nil {
		timing.span.SetAttributes(attribute.String("outcome", outcome))
		timing.span.End()
	}
	h.queryDuration.Record(ctx, time.Since(timing.start).Seconds(), metric.WithAttributes(labels...))
}

// StartJob measures a work unit. Call the returned function with its result.
// Idle polls are not work units. No payload or identifiers are recorded.
func StartJob(ctx context.Context) func(error) {
	metrics, _ := ctx.Value(jobMetricsKey{}).(*Metrics)
	job, _ := ctx.Value(jobKey{}).(Job)
	if metrics == nil || job == "" {
		return func(error) {}
	}
	start := time.Now()
	return func(err error) {
		outcome := "success"
		switch {
		case errors.Is(err, context.DeadlineExceeded):
			outcome = "timeout"
		case errors.Is(err, context.Canceled):
			outcome = "cancelled"
		case err != nil:
			outcome = "error"
		}
		metrics.jobDuration.Record(ctx, time.Since(start).Seconds(), metric.WithAttributes(
			attribute.String("job", string(job)), attribute.String("outcome", outcome)))
	}
}
