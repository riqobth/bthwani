package observability

import (
	"math"
	"slices"
	"time"
)

type Interval struct {
	From                    time.Time `json:"from"`
	To                      time.Time `json:"to"`
	Partial                 bool      `json:"partial"`
	Requests                uint64    `json:"requests"`
	Errors                  uint64    `json:"errors"`
	P95Millis               *float64  `json:"p95Millis"`
	Queries                 uint64    `json:"queries"`
	JobQueries              uint64    `json:"jobQueries"`
	QueryErrors             uint64    `json:"queryErrors"`
	QueryP95Millis          *float64  `json:"queryP95Millis"`
	Jobs                    uint64    `json:"jobs"`
	JobErrors               uint64    `json:"jobErrors"`
	JobP95Millis            *float64  `json:"jobP95Millis"`
	Dependencies            uint64    `json:"dependencies"`
	DependencyErrors        uint64    `json:"dependencyErrors"`
	DependencyP95Millis     *float64  `json:"dependencyP95Millis"`
	WebhookQueueAvailable   bool      `json:"webhookQueueAvailable"`
	WebhookOldestDueSeconds *float64  `json:"webhookOldestDueSeconds"`
}

type routeKey struct{ method, route string }

type RouteSummary struct {
	Method    string   `json:"method"`
	Route     string   `json:"route"`
	Count     uint64   `json:"count"`
	Errors    uint64   `json:"errors"`
	P95Millis *float64 `json:"p95Millis"`
}

func histogramDelta(begin, end histogram) (histogram, bool) {
	if !begin.start.Equal(end.start) || end.count < begin.count ||
		!slices.Equal(begin.bounds, end.bounds) || len(begin.buckets) != len(end.buckets) {
		return histogram{}, false
	}
	if begin.count == end.count {
		return histogram{}, slices.Equal(begin.buckets, end.buckets)
	}
	delta := histogram{bounds: end.bounds, count: end.count - begin.count, buckets: make([]uint64, len(end.buckets))}
	for i := range delta.buckets {
		if end.buckets[i] < begin.buckets[i] {
			return histogram{}, false
		}
		delta.buckets[i] = end.buckets[i] - begin.buckets[i]
	}
	return delta, true
}

func mergeHistogram(dst *histogram, source histogram) bool {
	if dst.buckets == nil {
		dst.bounds = source.bounds
		dst.buckets = make([]uint64, len(source.buckets))
	}
	if !slices.Equal(dst.bounds, source.bounds) || len(dst.buckets) != len(source.buckets) {
		return false
	}
	dst.count += source.count
	for i := range dst.buckets {
		dst.buckets[i] += source.buckets[i]
	}
	return true
}

// Histograms report bucket upper bounds. Values in the overflow bucket have
// no finite upper bound and are deliberately left unavailable.
func percentile95(h histogram) *float64 {
	if h.count == 0 {
		return nil
	}
	target := uint64(math.Ceil(float64(h.count) * .95))
	var cumulative uint64
	for i, n := range h.buckets {
		cumulative += n
		if cumulative >= target {
			if i >= len(h.bounds) {
				return nil
			}
			value := h.bounds[i] * 1000
			return &value
		}
	}
	return nil
}

func interval(before, after sample, maxGap time.Duration) Interval {
	point := Interval{From: before.at, To: after.at, Partial: before.partial || after.partial ||
		after.at.Sub(before.at) > maxGap || !after.at.After(before.at)}
	if after.webhookQueue != nil {
		point.WebhookQueueAvailable = true
		point.WebhookOldestDueSeconds = after.webhookQueue.OldestDueSeconds
	}
	var http, queries, jobs, dependencies histogram
	for key := range before.series {
		if _, ok := after.series[key]; !ok {
			point.Partial = true
		}
	}
	for key, end := range after.series {
		begin, exists := before.series[key]
		if !exists {
			begin = histogram{start: end.start, bounds: end.bounds, buckets: make([]uint64, len(end.buckets))}
		}
		delta, valid := histogramDelta(begin, end)
		if !valid {
			point.Partial = true
			continue
		}
		if delta.count == 0 {
			continue
		}
		if key.kind == "http.server.request.duration" {
			point.Requests += delta.count
			if key.status >= 500 {
				point.Errors += delta.count
			}
			if !mergeHistogram(&http, delta) {
				point.Partial = true
			}
		} else if key.kind == "dependency.request.duration" {
			point.Dependencies += delta.count
			if key.outcome != "success" {
				point.DependencyErrors += delta.count
			}
			if !mergeHistogram(&dependencies, delta) {
				point.Partial = true
			}
		} else if key.kind == "job.execution.duration" {
			point.Jobs += delta.count
			if key.outcome != "success" {
				point.JobErrors += delta.count
			}
			if !mergeHistogram(&jobs, delta) {
				point.Partial = true
			}
		} else if key.kind == "db.query.duration" {
			point.Queries += delta.count
			if key.job != "" {
				point.JobQueries += delta.count
			}
			if key.outcome != "success" {
				point.QueryErrors += delta.count
			}
			if !mergeHistogram(&queries, delta) {
				point.Partial = true
			}
		}
	}
	point.P95Millis = percentile95(http)
	point.QueryP95Millis = percentile95(queries)
	point.JobP95Millis = percentile95(jobs)
	point.DependencyP95Millis = percentile95(dependencies)
	return point
}
