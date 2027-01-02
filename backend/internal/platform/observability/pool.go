package observability

import (
	"context"

	"github.com/jackc/pgx/v5/pgxpool"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric"
)

// ObservePool reads pgx's in-memory statistics during collection. It never
// acquires a connection or queries PostgreSQL.
func (h *Metrics) ObservePool(pool *pgxpool.Pool) error {
	meter := h.provider.Meter("bthwani.platform.postgres")
	connections, err := meter.Int64ObservableGauge("bthwani.db.pool.connections")
	if err != nil {
		return err
	}
	limit, err := meter.Int64ObservableGauge("bthwani.db.pool.limit")
	if err != nil {
		return err
	}
	acquires, err := meter.Int64ObservableCounter("bthwani.db.pool.acquires")
	if err != nil {
		return err
	}
	wait, err := meter.Float64ObservableCounter("bthwani.db.pool.empty_wait", metric.WithUnit("s"))
	if err != nil {
		return err
	}
	registration, err := meter.RegisterCallback(func(_ context.Context, observer metric.Observer) error {
		stats := pool.Stat()
		for _, state := range []struct {
			name  string
			count int32
		}{{"used", stats.AcquiredConns()}, {"idle", stats.IdleConns()}, {"constructing", stats.ConstructingConns()}} {
			observer.ObserveInt64(connections, int64(state.count), metric.WithAttributes(attribute.String("state", state.name)))
		}
		observer.ObserveInt64(limit, int64(stats.MaxConns()))
		observer.ObserveInt64(acquires, stats.AcquireCount(), metric.WithAttributes(attribute.String("outcome", "acquired")))
		observer.ObserveInt64(acquires, stats.CanceledAcquireCount(), metric.WithAttributes(attribute.String("outcome", "cancelled")))
		observer.ObserveInt64(acquires, stats.EmptyAcquireCount(), metric.WithAttributes(attribute.String("outcome", "empty")))
		observer.ObserveFloat64(wait, stats.EmptyAcquireWaitTime().Seconds())
		return nil
	}, connections, limit, acquires, wait)
	if err != nil {
		return err
	}
	h.pool = registration
	return nil
}
