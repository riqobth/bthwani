package observability

import (
	"context"
	"errors"
	"os"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"
)

func TestQueryMetricsExcludeSQLAndClassifyFailures(t *testing.T) {
	h, err := New()
	if err != nil {
		t.Fatal(err)
	}
	defer h.Shutdown(context.Background())
	for _, failure := range []error{nil, context.DeadlineExceeded, context.Canceled,
		&pgconn.PgError{Code: "57014", Message: "private"}, errors.New("private")} {
		ctx := h.TraceQueryStart(context.Background(), nil, pgx.TraceQueryStartData{
			SQL: "SELECT 'private'", Args: []any{"private"},
		})
		h.TraceQueryEnd(ctx, nil, pgx.TraceQueryEndData{Err: failure})
	}
	snapshot, err := h.Snapshot(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	counts := map[string]uint64{}
	for _, scope := range snapshot.ScopeMetrics {
		for _, measurement := range scope.Metrics {
			if measurement.Name != "db.query.duration" {
				continue
			}
			histogram, ok := measurement.Data.(metricdata.Histogram[float64])
			if !ok {
				t.Fatal("unexpected query metric")
			}
			for _, point := range histogram.DataPoints {
				outcome, ok := point.Attributes.Value(attribute.Key("outcome"))
				if !ok || point.Attributes.Len() != 1 {
					t.Fatal("unexpected query labels")
				}
				counts[outcome.AsString()] += point.Count
			}
		}
	}
	if counts["success"] != 1 || counts["timeout"] != 1 || counts["cancelled"] != 2 || counts["error"] != 1 || len(counts) != 4 {
		t.Fatalf("unexpected outcomes %v", counts)
	}
}

func TestQueryMetricsWithLocalPostgres(t *testing.T) {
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
	h, err := New()
	if err != nil {
		t.Fatal(err)
	}
	defer h.Shutdown(context.Background())
	config.ConnConfig.Tracer = h
	pool, err := pgxpool.NewWithConfig(ctx, config)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	if _, err := pool.Exec(ctx, "SELECT 1"); err != nil {
		t.Fatal("local synthetic query failed")
	}
	deadline, stop := context.WithTimeout(ctx, 20*time.Millisecond)
	_, err = pool.Exec(deadline, "SELECT pg_sleep(0.2)")
	stop()
	if err == nil {
		t.Fatal("expected query timeout")
	}
	snapshot, err := h.Snapshot(ctx)
	if err != nil {
		t.Fatal(err)
	}
	counts := map[string]uint64{}
	for _, scope := range snapshot.ScopeMetrics {
		for _, measurement := range scope.Metrics {
			if measurement.Name != "db.query.duration" {
				continue
			}
			histogram, ok := measurement.Data.(metricdata.Histogram[float64])
			if !ok {
				t.Fatal("unexpected query metric")
			}
			for _, point := range histogram.DataPoints {
				outcome, _ := point.Attributes.Value(attribute.Key("outcome"))
				counts[outcome.AsString()] += point.Count
			}
		}
	}
	if counts["success"] < 1 || counts["timeout"] < 1 {
		t.Fatalf("missing query outcomes %v", counts)
	}
}

func BenchmarkQueryMetrics(b *testing.B) {
	h, err := New()
	if err != nil {
		b.Fatal(err)
	}
	defer h.Shutdown(context.Background())
	ctx := context.Background()
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		started := h.TraceQueryStart(ctx, nil, pgx.TraceQueryStartData{})
		h.TraceQueryEnd(started, nil, pgx.TraceQueryEndData{})
	}
}
