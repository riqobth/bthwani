package observability

import (
	"fmt"
	"testing"
	"time"
)

func TestDashboardAggregatesIntervalsAndRoutes(t *testing.T) {
	start := time.Now().UTC()
	http := seriesKey{kind: "http.server.request.duration", route: "/stores/{id}", method: "GET", status: 200}
	failure := http
	failure.status = 500
	query := seriesKey{kind: "db.query.duration", outcome: "timeout", job: "order_attention"}
	hist := func(count uint64, buckets ...uint64) histogram {
		return histogram{start: start, count: count, bounds: []float64{.01, .1}, buckets: buckets}
	}
	h := History{samples: []sample{
		{at: start, series: map[seriesKey]histogram{http: hist(10, 10, 0, 0)}},
		{at: start.Add(15 * time.Second), series: map[seriesKey]histogram{
			http: hist(29, 29, 0, 0), failure: hist(1, 0, 1, 0), query: hist(2, 0, 2, 0),
		}},
		{at: start.Add(30 * time.Second), series: map[seriesKey]histogram{
			http: hist(39, 39, 0, 0), failure: hist(2, 0, 2, 0), query: hist(3, 0, 3, 0),
		}},
	}}
	r := h.Report(time.Minute, start.Add(30*time.Second))
	if len(r.Timeline) != 2 || r.Timeline[0].Requests != 20 || r.Timeline[0].Errors != 1 ||
		r.Timeline[0].JobQueries != 2 || r.Timeline[0].QueryErrors != 2 ||
		r.Timeline[0].P95Millis == nil || *r.Timeline[0].P95Millis != 10 ||
		r.Timeline[1].Queries != 1 || r.Timeline[1].QueryP95Millis == nil || *r.Timeline[1].QueryP95Millis != 100 {
		t.Fatalf("incorrect intervals %+v", r.Timeline)
	}
	if len(r.Routes) != 1 || r.Routes[0].Count != 31 || r.Routes[0].Errors != 2 ||
		r.Routes[0].P95Millis == nil || *r.Routes[0].P95Millis != 100 ||
		r.P95Millis == nil || *r.P95Millis != 100 {
		t.Fatalf("incorrect merged histogram %+v", r)
	}
	h.samples[2].series[http] = histogram{start: start.Add(20 * time.Second), count: 1, bounds: []float64{.01, .1}, buckets: []uint64{1, 0, 0}}
	r = h.Report(time.Minute, start.Add(30*time.Second))
	if !r.Timeline[1].Partial || r.Timeline[1].Requests != 1 {
		t.Fatalf("reset not marked: %+v", r.Timeline[1])
	}
}

func BenchmarkDayReport(b *testing.B) {
	start := time.Now().UTC()
	makeSample := func(step int) sample {
		s := sample{at: start.Add(time.Duration(step) * sampleInterval), series: map[seriesKey]histogram{}}
		for i := 0; i < 256; i++ {
			key := seriesKey{kind: "http.server.request.duration", route: fmt.Sprintf("/route/%d", i), method: "GET", status: 200}
			n := uint64(step)
			s.series[key] = histogram{start: start, count: n, bounds: []float64{.01, .1}, buckets: []uint64{n, 0, 0}}
		}
		return s
	}
	h := History{}
	for step := 0; step < 5760-60; step += archiveStride {
		h.archive = append(h.archive, makeSample(step))
	}
	for step := 5760 - 60; step <= 5760; step++ {
		h.samples = append(h.samples, makeSample(step))
	}
	b.ReportAllocs()
	b.ResetTimer()
	for range b.N {
		h.Report(24*time.Hour, h.samples[len(h.samples)-1].at)
	}
}

func TestPercentileOverflowAndIncompatibleBuckets(t *testing.T) {
	h := histogram{count: 1, bounds: []float64{.1}, buckets: []uint64{0, 1}}
	if percentile95(h) != nil {
		t.Fatal("overflow should not claim a finite percentile")
	}
	if _, ok := histogramDelta(h, histogram{count: 2, bounds: []float64{.2}, buckets: []uint64{0, 2}}); ok {
		t.Fatal("incompatible histogram accepted")
	}
}

func TestDayWindowUsesCoarseCheckpointsAndRecentSamples(t *testing.T) {
	start := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	key := seriesKey{kind: "http.server.request.duration", route: "/test", method: "GET", status: 200}
	makeSample := func(step int) sample {
		n := uint64(step)
		return sample{at: start.Add(time.Duration(step) * sampleInterval), series: map[seriesKey]histogram{
			key: {start: start, count: n, bounds: []float64{.01}, buckets: []uint64{n, 0}},
		}}
	}
	h := History{}
	for step := 0; step <= 5762; step += archiveStride {
		h.archive = append(h.archive, makeSample(step))
	}
	for step := 5762 - 60; step <= 5762; step++ {
		h.samples = append(h.samples, makeSample(step))
	}
	r := h.Report(24*time.Hour, h.samples[len(h.samples)-1].at)
	if r.Partial || !r.From.Equal(start.Add(15*time.Minute)) || r.Requests != 5702 ||
		len(r.Timeline) > 160 || len(r.Timeline) < 150 {
		t.Fatalf("incorrect day window from %v, requests %d, points %d, partial %v", r.From, r.Requests, len(r.Timeline), r.Partial)
	}
	for _, p := range r.Timeline {
		if p.Partial {
			t.Fatalf("valid checkpoint marked incomplete: %+v", p)
		}
	}
}
