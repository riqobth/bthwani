// Package observability owns bounded, in-process platform diagnostics.
package observability

import (
	"context"
	"math/rand/v2"
	"net/http"
	"strings"
	"time"

	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric"
	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"
	sdktrace "go.opentelemetry.io/otel/sdk/trace"
	"go.opentelemetry.io/otel/trace"
)

type Metrics struct {
	provider           *sdkmetric.MeterProvider
	reader             *sdkmetric.ManualReader
	requests           metric.Int64Counter
	duration           metric.Float64Histogram
	queryDuration      metric.Float64Histogram
	jobDuration        metric.Float64Histogram
	dependencyDuration metric.Float64Histogram
	pool               metric.Registration
	traces             *traceStore
	traceProvider      *sdktrace.TracerProvider
	tracer             trace.Tracer
	traceRate          float64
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
		sdkmetric.NewView(sdkmetric.Instrument{Name: "job.execution.duration"}, stream),
		sdkmetric.NewView(sdkmetric.Instrument{Name: "dependency.request.duration"}, stream),
	), sdkmetric.WithCardinalityLimit(256))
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
	jobDuration, err := provider.Meter("bthwani.platform.jobs").Float64Histogram("job.execution.duration", metric.WithUnit("s"))
	if err != nil {
		return nil, err
	}
	dependencyDuration, err := provider.Meter("bthwani.platform.dependencies").Float64Histogram("dependency.request.duration", metric.WithUnit("s"))
	if err != nil {
		return nil, err
	}
	traces := &traceStore{pending: make(map[trace.TraceID]*pendingTrace)}
	traceProvider := sdktrace.NewTracerProvider(sdktrace.WithSampler(sdktrace.AlwaysSample()), sdktrace.WithSpanProcessor(traces))
	return &Metrics{provider: provider, reader: reader, requests: requests, duration: duration, queryDuration: queryDuration, jobDuration: jobDuration, dependencyDuration: dependencyDuration,
		traces: traces, traceProvider: traceProvider, tracer: traceProvider.Tracer("bthwani.platform"), traceRate: traceSampleRate}, nil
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
	_ = h.traceProvider.Shutdown(ctx)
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
		r = r.WithContext(context.WithValue(r.Context(), metricsKey{}, h))
		// Select local roots before allocating an SDK span for the common,
		// unsampled request. No incoming trace context is trusted.
		var span trace.Span
		if rand.Float64() < h.traceRate {
			ctx, root := h.tracer.Start(r.Context(), "http.request", trace.WithNewRoot())
			span = root
			r = r.WithContext(ctx)
		} else if trace.SpanFromContext(r.Context()).IsRecording() {
			r = r.WithContext(trace.ContextWithSpanContext(r.Context(), trace.SpanContext{}))
		}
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
			if span != nil {
				span.SetAttributes(attribute.String("http.route", route),
					attribute.String("http.request.method", methodLabel(r.Method)), attribute.Int("http.response.status_code", status))
				span.End()
			}
			if failure != nil {
				panic(failure)
			}
		}()
		next.ServeHTTP(recorder, r)
	})
}
