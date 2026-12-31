// Package observability owns bounded, in-process platform diagnostics.
package observability

import (
	"context"
	"net/http"
	"strings"
	"time"

	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric"
	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"
)

type Metrics struct {
	provider      *sdkmetric.MeterProvider
	reader        *sdkmetric.ManualReader
	requests      metric.Int64Counter
	duration      metric.Float64Histogram
	queryDuration metric.Float64Histogram
	pool          metric.Registration
}

func New() (*Metrics, error) {
	reader := sdkmetric.NewManualReader()
	stream := sdkmetric.Stream{
		Aggregation: sdkmetric.AggregationExplicitBucketHistogram{
			Boundaries: []float64{.005, .01, .025, .05, .1, .25, .5, 1, 2.5, 5, 10, 20},
		},
	}
	provider := sdkmetric.NewMeterProvider(sdkmetric.WithReader(reader), sdkmetric.WithView(
		sdkmetric.NewView(sdkmetric.Instrument{Name: "http.server.request.duration"}, stream),
		sdkmetric.NewView(sdkmetric.Instrument{Name: "db.query.duration"}, stream),
	), sdkmetric.WithCardinalityLimit(2000))
	meter := provider.Meter("bthwani.platform.http")
	requests, err := meter.Int64Counter("http.server.requests")
	if err != nil {
		return nil, err
	}
	duration, err := meter.Float64Histogram("http.server.request.duration", metric.WithUnit("s"))
	if err != nil {
		return nil, err
	}
	queryDuration, err := provider.Meter("bthwani.platform.postgres").Float64Histogram("db.query.duration", metric.WithUnit("s"))
	if err != nil {
		return nil, err
	}
	return &Metrics{provider: provider, reader: reader, requests: requests, duration: duration, queryDuration: queryDuration}, nil
}

// Snapshot collects cumulative aggregates without exporting request data.
func (h *Metrics) Snapshot(ctx context.Context) (metricdata.ResourceMetrics, error) {
	var result metricdata.ResourceMetrics
	err := h.reader.Collect(ctx, &result)
	return result, err
}

func (h *Metrics) Shutdown(ctx context.Context) error {
	if h.pool != nil {
		_ = h.pool.Unregister()
	}
	return h.provider.Shutdown(ctx)
}

type statusWriter struct {
	http.ResponseWriter
	status int
}

func (w *statusWriter) Unwrap() http.ResponseWriter { return w.ResponseWriter }

func (w *statusWriter) WriteHeader(status int) {
	if status >= 200 && w.status == 0 {
		w.status = status
	}
	w.ResponseWriter.WriteHeader(status)
}

func (w *statusWriter) Write(data []byte) (int, error) {
	if w.status == 0 {
		w.status = http.StatusOK
	}
	return w.ResponseWriter.Write(data)
}

func methodLabel(method string) string {
	switch method {
	case "GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS":
		return method
	default:
		return "OTHER"
	}
}

func (h *Metrics) WrapHTTP(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		recorder := &statusWriter{ResponseWriter: w}
		defer func() {
			failure := recover()
			route := r.Pattern
			if _, path, ok := strings.Cut(route, " "); ok {
				route = path
			}
			if route == "" || len(route) > 300 {
				route = "unmatched"
			}
			status := recorder.status
			if failure != nil && status == 0 {
				status = http.StatusInternalServerError
			} else if status == 0 {
				status = http.StatusOK
			}
			labels := metric.WithAttributes(
				attribute.String("http.route", route),
				attribute.String("http.request.method", methodLabel(r.Method)),
				attribute.Int("http.response.status_code", status),
			)
			h.requests.Add(r.Context(), 1, labels)
			h.duration.Record(r.Context(), time.Since(start).Seconds(), labels)
			if failure != nil {
				panic(failure)
			}
		}()
		next.ServeHTTP(recorder, r)
	})
}
