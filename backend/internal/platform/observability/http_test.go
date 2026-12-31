package observability

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"
)

func TestHTTPAggregatesTemplatesWithoutRequestData(t *testing.T) {
	h, err := New()
	if err != nil {
		t.Fatal(err)
	}
	defer h.Shutdown(context.Background())
	mux := http.NewServeMux()
	mux.HandleFunc("GET /stores/{id}", func(w http.ResponseWriter, r *http.Request) {
		if r.PathValue("id") == "3" {
			http.Error(w, "failed", http.StatusServiceUnavailable)
			return
		}
		_, _ = w.Write([]byte("ok"))
	})
	handler := h.WrapHTTP(mux)
	for _, path := range []string{"/stores/1?token=secret", "/stores/2", "/stores/3"} {
		handler.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest("GET", path, nil))
	}
	snapshot, err := h.Snapshot(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	counts := map[int64]int64{}
	var histogramCount uint64
	for _, scope := range snapshot.ScopeMetrics {
		for _, measurement := range scope.Metrics {
			switch data := measurement.Data.(type) {
			case metricdata.Sum[int64]:
				for _, point := range data.DataPoints {
					route, _ := point.Attributes.Value(attribute.Key("http.route"))
					status, _ := point.Attributes.Value(attribute.Key("http.response.status_code"))
					method, _ := point.Attributes.Value(attribute.Key("http.request.method"))
					if route.AsString() != "/stores/{id}" || method.AsString() != "GET" ||
						point.Attributes.Len() != 3 || strings.Contains(route.AsString(), "secret") {
						t.Fatalf("unexpected labels %v", point.Attributes)
					}
					counts[status.AsInt64()] += point.Value
				}
			case metricdata.Histogram[float64]:
				for _, point := range data.DataPoints {
					histogramCount += point.Count
				}
			}
		}
	}
	if counts[200] != 2 || counts[503] != 1 || histogramCount != 3 {
		t.Fatalf("counts %v histogram count %d", counts, histogramCount)
	}
}

func TestHTTPPreservesPanicAndUnmatchedRoute(t *testing.T) {
	h, err := New()
	if err != nil {
		t.Fatal(err)
	}
	defer h.Shutdown(context.Background())
	func() {
		defer func() {
			if recover() != "failure" {
				t.Error("handler panic was not preserved")
			}
		}()
		h.WrapHTTP(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
			panic("failure")
		})).ServeHTTP(httptest.NewRecorder(), httptest.NewRequest("UNUSUAL", "/private/secret", nil))
	}()
	snapshot, err := h.Snapshot(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	var sum metricdata.Sum[int64]
	for _, scope := range snapshot.ScopeMetrics {
		for _, measurement := range scope.Metrics {
			if measurement.Name == "http.server.requests" {
				sum, _ = measurement.Data.(metricdata.Sum[int64])
			}
		}
	}
	if len(sum.DataPoints) != 1 {
		t.Fatalf("unexpected count points %d", len(sum.DataPoints))
	}
	attrs := sum.DataPoints[0].Attributes
	route, _ := attrs.Value(attribute.Key("http.route"))
	method, _ := attrs.Value(attribute.Key("http.request.method"))
	status, _ := attrs.Value(attribute.Key("http.response.status_code"))
	if route.AsString() != "unmatched" || method.AsString() != "OTHER" || status.AsInt64() != 500 {
		t.Fatalf("unexpected labels %v", attrs)
	}
}

func BenchmarkHTTP(b *testing.B) {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /stores/{id}", func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusNoContent)
	})
	h, err := New()
	if err != nil {
		b.Fatal(err)
	}
	defer h.Shutdown(context.Background())
	for name, handler := range map[string]http.Handler{"plain": mux, "instrumented": h.WrapHTTP(mux)} {
		b.Run(name, func(b *testing.B) {
			request := httptest.NewRequest("GET", "/stores/1", nil)
			b.ReportAllocs()
			for b.Loop() {
				handler.ServeHTTP(httptest.NewRecorder(), request)
			}
		})
	}
}
