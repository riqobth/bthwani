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
	h.queryDuration.Record(ctx, time.Since(start).Seconds(),
		metric.WithAttributes(attribute.String("outcome", outcome)))
}
