package observability

import (
	"context"
	"errors"
	"fmt"
	"math"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/google/uuid"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric"
)

func TestHistoryWindowsAndReset(t *testing.T) {
	start := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	key := seriesKey{kind: "http.server.request.duration", route: "/stores/{id}", method: "GET", status: 500}
	hist := func(count uint64, epoch time.Time) histogram {
		return histogram{start: epoch, count: count, bounds: []float64{.01, .1}, buckets: []uint64{0, count, 0}}
	}
	h := &History{samples: []sample{
		{at: start, series: map[seriesKey]histogram{key: hist(10, start)}},
		{at: start.Add(15 * time.Second), series: map[seriesKey]histogram{key: hist(30, start)}, pool: map[string]int64{"used": 2}},
	}}
	r := h.Report(15*time.Second, start.Add(15*time.Second))
	if r.Partial || r.Stale || r.Requests != 20 || r.Errors != 20 || r.Pool["used"] != 2 ||
		len(r.HTTP) != 1 || r.HTTP[0].P95Millis == nil || *r.HTTP[0].P95Millis != 100 {
		t.Fatalf("unexpected report %+v", r)
	}
	r = h.Report(5*time.Minute, start.Add(2*time.Minute))
	if !r.Partial || !r.Stale {
		t.Fatal("missing history or stale data not marked")
	}
	h.samples[1].series[key] = hist(1, start.Add(30*time.Second))
	r = h.Report(15*time.Second, start.Add(15*time.Second))
	if !r.Partial || r.Requests != 0 {
		t.Fatal("reset counted as a valid interval")
	}
}

func TestHistoryNewSeriesAndBoundedRows(t *testing.T) {
	start := time.Now().UTC()
	series := map[seriesKey]histogram{}
	for i := 0; i < 105; i++ {
		key := seriesKey{kind: "http.server.request.duration", route: fmt.Sprintf("/route/%d", i), method: "GET", status: 200}
		series[key] = histogram{start: start, count: 1, bounds: []float64{.1}, buckets: []uint64{1, 0}}
	}
	h := &History{samples: []sample{{at: start, series: map[seriesKey]histogram{}}, {at: start.Add(15 * time.Second), series: series}}}
	r := h.Report(15*time.Second, start.Add(15*time.Second))
	if r.Partial || !r.Truncated || len(r.HTTP) != 100 || r.Requests != 105 {
		t.Fatalf("unexpected report %+v", r)
	}
}

func TestHistoryPoolWaitWindow(t *testing.T) {
	start := time.Now().UTC()
	before, after := 0.1, 0.35
	h := &History{samples: []sample{
		{at: start, pool: map[string]int64{"empty": 4, "cancelled": 1}, waitSeconds: &before},
		{at: start.Add(time.Minute), pool: map[string]int64{"empty": 7, "cancelled": 2}, waitSeconds: &after},
	}}
	r := h.Report(time.Minute, start.Add(time.Minute))
	if r.PoolWaitMillis == nil || math.Abs(*r.PoolWaitMillis-250) > 0.001 ||
		r.PoolWaitCount == nil || *r.PoolWaitCount != 3 || r.PoolCancelled == nil || *r.PoolCancelled != 1 {
		t.Fatalf("unexpected pool window %+v", r)
	}
}

func TestReportChecksGrantEveryTime(t *testing.T) {
	allowed := true
	var failure error
	checks := 0
	h := NewHandler(&History{}, func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return uuid.New(), true },
		func(context.Context, uuid.UUID) (bool, error) { checks++; return allowed, failure })
	for _, expected := range []int{200, 403, 503} {
		w := httptest.NewRecorder()
		h.ServeReport(w, httptest.NewRequest("GET", "/operator/system/observability", nil), 1)
		if w.Code != expected || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatalf("status %d", w.Code)
		}
		allowed = false
		if checks == 2 {
			failure = errors.New("private")
		}
	}
	if checks != 3 {
		t.Fatal("grant was not rechecked")
	}
}

func BenchmarkHistoryCollect(b *testing.B) {
	metrics, err := New()
	if err != nil {
		b.Fatal(err)
	}
	defer metrics.Shutdown(context.Background())
	for i := 0; i < 200; i++ {
		metrics.duration.Record(context.Background(), .01, metric.WithAttributes(
			attribute.String("http.route", fmt.Sprintf("/synthetic/%d", i)),
			attribute.String("http.request.method", "GET"), attribute.Int("http.response.status_code", 200)))
	}
	h := &History{}
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		h.collect(context.Background(), metrics)
	}
}
