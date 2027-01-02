package observability

import (
	"context"
	"os"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"
)

func TestPoolObservationDoesNotConnect(t *testing.T) {
	ctx := context.Background()
	config, err := pgxpool.ParseConfig("postgres://test:test@127.0.0.1:1/test?sslmode=disable")
	if err != nil {
		t.Fatal(err)
	}
	config.MinConns = 0
	config.MinIdleConns = 0
	config.MaxConns = 4
	pool, err := pgxpool.NewWithConfig(ctx, config)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	h, err := New()
	if err != nil {
		t.Fatal(err)
	}
	defer h.Shutdown(ctx)
	if err := h.ObservePool(pool); err != nil {
		t.Fatal(err)
	}
	snapshot, err := h.Snapshot(ctx)
	if err != nil {
		t.Fatal(err)
	}
	found := false
	for _, scope := range snapshot.ScopeMetrics {
		for _, measurement := range scope.Metrics {
			if measurement.Name == "bthwani.db.pool.limit" {
				gauge, ok := measurement.Data.(metricdata.Gauge[int64])
				if !ok || len(gauge.DataPoints) != 1 || gauge.DataPoints[0].Value != 4 {
					t.Fatalf("unexpected pool limit %v", measurement.Data)
				}
				found = true
			}
		}
	}
	if !found || pool.Stat().TotalConns() != 0 {
		t.Fatal("pool observation missing or acquired a connection")
	}
}

func TestPoolObservationWithLocalPostgres(t *testing.T) {
	dsn := os.Getenv("BTHWANI_TEST_POOL_DSN")
	if dsn == "" {
		t.Skip("local synthetic PostgreSQL not configured")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	config, err := pgxpool.ParseConfig(dsn)
	if err != nil || config.ConnConfig.Host != "127.0.0.1" || config.ConnConfig.Database != "stores" {
		t.Fatal("isolated local synthetic PostgreSQL required")
	}
	pool, err := pgxpool.NewWithConfig(ctx, config)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	conn, err := pool.Acquire(ctx)
	if err != nil {
		t.Fatal("local PostgreSQL connection failed")
	}
	defer conn.Release()
	h, err := New()
	if err != nil {
		t.Fatal(err)
	}
	defer h.Shutdown(ctx)
	if err := h.ObservePool(pool); err != nil {
		t.Fatal(err)
	}
	snapshot, err := h.Snapshot(ctx)
	if err != nil {
		t.Fatal(err)
	}
	for _, scope := range snapshot.ScopeMetrics {
		for _, measurement := range scope.Metrics {
			if measurement.Name != "bthwani.db.pool.connections" {
				continue
			}
			gauge, ok := measurement.Data.(metricdata.Gauge[int64])
			if !ok {
				t.Fatal("unexpected pool gauge")
			}
			for _, point := range gauge.DataPoints {
				for _, label := range point.Attributes.ToSlice() {
					if label.Key == "state" && label.Value.AsString() == "used" && point.Value >= 1 {
						return
					}
				}
			}
		}
	}
	t.Fatal("acquired connection not observed")
}
