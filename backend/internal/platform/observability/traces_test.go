package observability

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	sdktrace "go.opentelemetry.io/otel/sdk/trace"
)

func testTraces(t *testing.T, sampler sdktrace.Sampler) *Metrics {
	t.Helper()
	h, err := New()
	if err != nil {
		t.Fatal(err)
	}
	_ = h.traceProvider.Shutdown(context.Background())
	h.traceProvider = sdktrace.NewTracerProvider(sdktrace.WithSampler(sampler), sdktrace.WithSpanProcessor(h.traces))
	h.tracer = h.traceProvider.Tracer("test")
	h.traceRate = 1
	t.Cleanup(func() { _ = h.Shutdown(context.Background()) })
	return h
}

func TestTraceSamplesCorrelateWithoutPrivateData(t *testing.T) {
	h := testTraces(t, sdktrace.AlwaysSample())
	mux := http.NewServeMux()
	mux.HandleFunc("GET /stores/{id}", func(w http.ResponseWriter, r *http.Request) {
		ctx := h.TraceQueryStart(r.Context(), nil, pgx.TraceQueryStartData{SQL: "secret SQL", Args: []any{"secret argument"}})
		h.TraceQueryEnd(ctx, nil, pgx.TraceQueryEndData{Err: errors.New("private error")})
		w.WriteHeader(503)
	})
	h.WrapHTTP(mux).ServeHTTP(httptest.NewRecorder(), httptest.NewRequest("GET", "/stores/private?token=secret", nil))
	samples, dropped := h.traces.snapshot(time.Now().Add(-time.Minute), time.Now().Add(time.Second))
	if len(samples) != 1 || dropped != 0 || samples[0].Route != "/stores/{id}" || samples[0].Status != 503 ||
		samples[0].Queries != 1 || samples[0].QueryErrors != 1 {
		t.Fatalf("unexpected samples %+v dropped %d", samples, dropped)
	}
	encoded, _ := json.Marshal(samples)
	for _, private := range []string{"private", "secret", "token"} {
		if strings.Contains(string(encoded), private) {
			t.Fatal("private data in trace projection")
		}
	}
	h.traces.prune(time.Now().Add(16 * time.Minute))
	samples, _ = h.traces.snapshot(time.Time{}, time.Now().Add(time.Hour))
	if len(samples) != 0 {
		t.Fatal("expired trace retained")
	}
}

func TestTraceRetentionBoundAndSampling(t *testing.T) {
	h := testTraces(t, sdktrace.AlwaysSample())
	handler := h.WrapHTTP(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(200) }))
	for i := 0; i < maxTraceSamples+2; i++ {
		handler.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest("GET", fmt.Sprintf("/%d", i), nil))
	}
	samples, dropped := h.traces.snapshot(time.Now().Add(-time.Minute), time.Now().Add(time.Second))
	if len(samples) != 100 || dropped != 2 {
		t.Fatalf("samples %d dropped %d", len(samples), dropped)
	}
	none := testTraces(t, sdktrace.NeverSample())
	none.WrapHTTP(handler).ServeHTTP(httptest.NewRecorder(), httptest.NewRequest("GET", "/", nil))
	samples, _ = none.traces.snapshot(time.Time{}, time.Now().Add(time.Second))
	if len(samples) != 0 {
		t.Fatal("unsampled trace retained")
	}
}

func TestUnsampledRequestDoesNotAttachToIncomingTrace(t *testing.T) {
	h := testTraces(t, sdktrace.AlwaysSample())
	h.traceRate = 0
	ctx, parent := h.tracer.Start(context.Background(), "external")
	defer parent.End()
	handler := h.WrapHTTP(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		query := h.TraceQueryStart(r.Context(), nil, pgx.TraceQueryStartData{})
		h.TraceQueryEnd(query, nil, pgx.TraceQueryEndData{})
		w.WriteHeader(200)
	}))
	handler.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest("GET", "/", nil).WithContext(ctx))
	if len(h.traces.pending) != 0 {
		t.Fatal("unsampled request attached database work to incoming trace")
	}
}
