package observability

import (
	"context"
	"sort"
	"sync"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"
)

const (
	sampleInterval = 15 * time.Second
	maxSamples     = 61
	archiveStride  = 60
	maxArchive     = 98
)

type seriesKey struct {
	kind, route, method, outcome, job string
	status                            int64
}

type histogram struct {
	start   time.Time
	count   uint64
	bounds  []float64
	buckets []uint64
}

type sample struct {
	at           time.Time
	series       map[seriesKey]histogram
	pool         map[string]int64
	waitSeconds  *float64
	postgres     *postgresSnapshot
	webhookQueue *WebhookQueueSnapshot
	partial      bool
}

// History retains recent samples and coarse checkpoints in process memory.
// Restarting the process discards history.
type History struct {
	mu          sync.RWMutex
	samples     []sample
	archive     []sample
	collections uint64
	failed      bool
	done        chan struct{}
	traces      *traceStore
}

func StartHistory(ctx context.Context, metrics *Metrics, postgres *pgxpool.Pool) *History {
	h := &History{done: make(chan struct{}), traces: metrics.traces}
	h.collect(ctx, metrics)
	go func() {
		defer close(h.done)
		h.collectPostgres(ctx, postgres)
		ticker := time.NewTicker(sampleInterval)
		defer ticker.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				h.collect(ctx, metrics)
				h.collectPostgres(ctx, postgres)
			}
		}
	}()
	return h
}

func (h *History) Wait() { <-h.done }

func stringLabel(attrs attribute.Set, key string) string {
	v, _ := attrs.Value(attribute.Key(key))
	return v.AsString()
}

func (h *History) collect(ctx context.Context, metrics *Metrics) {
	metrics.traces.prune(time.Now())
	snapshot, err := metrics.Snapshot(ctx)
	h.mu.Lock()
	defer h.mu.Unlock()
	if err != nil {
		h.failed = true
		return
	}
	h.failed = false
	s := sample{at: time.Now().UTC(), series: map[seriesKey]histogram{}, pool: map[string]int64{}}
	for _, scope := range snapshot.ScopeMetrics {
		for _, measurement := range scope.Metrics {
			switch data := measurement.Data.(type) {
			case metricdata.Histogram[float64]:
				if measurement.Name != "http.server.request.duration" && measurement.Name != "db.query.duration" && measurement.Name != "job.execution.duration" && measurement.Name != "dependency.request.duration" {
					continue
				}
				for _, p := range data.DataPoints {
					key := seriesKey{kind: measurement.Name}
					if key.kind == "http.server.request.duration" {
						key.route = stringLabel(p.Attributes, "http.route")
						key.method = stringLabel(p.Attributes, "http.request.method")
						status, ok := p.Attributes.Value(attribute.Key("http.response.status_code"))
						if !ok || key.route == "" || key.method == "" {
							s.partial = true
							continue
						}
						key.status = status.AsInt64()
					} else {
						key.outcome = stringLabel(p.Attributes, "outcome")
						key.job = stringLabel(p.Attributes, "job")
						if key.kind == "dependency.request.duration" {
							key.route = stringLabel(p.Attributes, "dependency")
						}
						if key.outcome == "" || (key.kind == "dependency.request.duration" && key.route == "") {
							s.partial = true
							continue
						}
					}
					s.series[key] = histogram{p.StartTime, p.Count, append([]float64(nil), p.Bounds...), append([]uint64(nil), p.BucketCounts...)}
				}
			case metricdata.Gauge[int64]:
				for _, p := range data.DataPoints {
					switch measurement.Name {
					case "bthwani.db.pool.connections":
						s.pool[stringLabel(p.Attributes, "state")] = p.Value
					case "bthwani.db.pool.limit":
						s.pool["limit"] = p.Value
					}
				}
			case metricdata.Sum[int64]:
				if measurement.Name == "bthwani.db.pool.acquires" {
					for _, p := range data.DataPoints {
						outcome := stringLabel(p.Attributes, "outcome")
						if outcome == "empty" || outcome == "cancelled" {
							s.pool[outcome] = p.Value
						}
					}
				}
			case metricdata.Sum[float64]:
				if measurement.Name == "bthwani.db.pool.empty_wait" && len(data.DataPoints) == 1 {
					value := data.DataPoints[0].Value
					s.waitSeconds = &value
				}
			}
		}
	}
	h.samples = append(h.samples, s)
	if h.collections%archiveStride == 0 {
		h.archive = append(h.archive, s)
		if len(h.archive) > maxArchive {
			copy(h.archive, h.archive[len(h.archive)-maxArchive:])
			clear(h.archive[maxArchive:])
			h.archive = h.archive[:maxArchive]
		}
	}
	h.collections++
	if len(h.samples) > maxSamples {
		copy(h.samples, h.samples[len(h.samples)-maxSamples:])
		clear(h.samples[maxSamples:])
		h.samples = h.samples[:maxSamples]
	}
}

type Row struct {
	Route     string   `json:"route"`
	Method    string   `json:"method"`
	Status    int64    `json:"status"`
	Outcome   string   `json:"outcome"`
	Job       string   `json:"job"`
	Count     uint64   `json:"count"`
	P95Millis *float64 `json:"p95Millis"`
}

type DependencyRow struct {
	Name      string   `json:"name"`
	Outcome   string   `json:"outcome"`
	Count     uint64   `json:"count"`
	P95Millis *float64 `json:"p95Millis"`
}

type Report struct {
	From            time.Time             `json:"from"`
	To              time.Time             `json:"to"`
	Partial         bool                  `json:"partial"`
	Stale           bool                  `json:"stale"`
	Truncated       bool                  `json:"truncated"`
	Requests        uint64                `json:"requests"`
	Errors          uint64                `json:"errors"`
	ClientErrors    uint64                `json:"clientErrors"`
	P95Millis       *float64              `json:"p95Millis"`
	Timeline        []Interval            `json:"timeline"`
	Routes          []RouteSummary        `json:"routes"`
	HTTP            []Row                 `json:"http"`
	Queries         []Row                 `json:"queries"`
	Jobs            []Row                 `json:"jobs"`
	Dependencies    []DependencyRow       `json:"dependencies"`
	Pool            map[string]int64      `json:"pool"`
	PoolWaitMillis  *float64              `json:"poolWaitMillis"`
	PoolWaitCount   *int64                `json:"poolWaitCount"`
	PoolCancelled   *int64                `json:"poolCancelled"`
	Traces          []TraceSample         `json:"traces"`
	TraceDropped    uint64                `json:"traceDropped"`
	TraceSampleRate float64               `json:"traceSampleRate"`
	PostgresState   string                `json:"postgresState"`
	Statements      []StatementFamily     `json:"statements"`
	DatabaseWaits   []DatabaseWait        `json:"databaseWaits"`
	WebhookQueue    *WebhookQueueSnapshot `json:"webhookQueue"`
}

// Report uses actual sample boundaries and marks incomplete intervals.
func (h *History) Report(window time.Duration, now time.Time) Report {
	h.mu.RLock()
	defer h.mu.RUnlock()
	r := Report{HTTP: []Row{}, Queries: []Row{}, Jobs: []Row{}, Dependencies: []DependencyRow{}, Timeline: []Interval{}, Routes: []RouteSummary{}, Pool: map[string]int64{}, Traces: []TraceSample{}, TraceSampleRate: traceSampleRate, PostgresState: "unavailable", Statements: []StatementFamily{}, DatabaseWaits: []DatabaseWait{}, Partial: true, Stale: true}
	if len(h.samples) == 0 {
		return r
	}
	last := h.samples[len(h.samples)-1]
	r.WebhookQueue = last.webhookQueue
	r.To = last.at
	r.Stale = h.failed || now.Sub(last.at) > 3*sampleInterval
	for key, value := range last.pool {
		if key == "used" || key == "idle" || key == "constructing" || key == "limit" {
			r.Pool[key] = value
		}
	}
	samples := h.samples
	if window > 15*time.Minute {
		samples = make([]sample, 0, len(h.archive)+len(h.samples))
		for _, candidate := range h.archive {
			if candidate.at.Before(h.samples[0].at) {
				samples = append(samples, candidate)
			}
		}
		samples = append(samples, h.samples...)
	}
	target := last.at.Add(-window)
	first := samples[0]
	for _, candidate := range samples {
		if candidate.at.After(target) {
			break
		}
		first = candidate
		r.Partial = false
	}
	if window > 15*time.Minute && !samples[0].at.After(target) {
		// Use the first checkpoint inside the window. Its actual time is returned.
		for _, candidate := range samples {
			if !candidate.at.Before(target) {
				first = candidate
				break
			}
		}
	}
	r.From = first.at
	for i := 1; i < len(samples); i++ {
		if samples[i-1].at.Before(first.at) {
			continue
		}
		maxGap := 2 * sampleInterval
		if samples[i-1].at.Before(h.samples[0].at) {
			maxGap = 16 * time.Minute
		}
		point := interval(samples[i-1], samples[i], maxGap)
		r.Timeline = append(r.Timeline, point)
		r.Partial = r.Partial || point.Partial
	}
	complete := !first.at.Equal(last.at)
	for _, candidate := range samples {
		if !candidate.at.Before(first.at) && candidate.postgres == nil {
			complete = false
		}
	}
	r.PostgresState, r.Statements, r.DatabaseWaits = postgresWindow(first.postgres, last.postgres, complete)
	if h.traces != nil {
		r.Traces, r.TraceDropped = h.traces.snapshot(r.From, r.To)
	}
	r.Partial = r.Partial || first.partial || last.partial || first.at.Equal(last.at)
	if !first.at.Equal(last.at) {
		if first.waitSeconds != nil && last.waitSeconds != nil && *last.waitSeconds >= *first.waitSeconds {
			value := (*last.waitSeconds - *first.waitSeconds) * 1000
			r.PoolWaitMillis = &value
		}
		for _, counter := range []struct {
			key    string
			target **int64
		}{
			{"empty", &r.PoolWaitCount}, {"cancelled", &r.PoolCancelled},
		} {
			before, okBefore := first.pool[counter.key]
			after, okAfter := last.pool[counter.key]
			if okBefore && okAfter && after >= before {
				value := after - before
				*counter.target = &value
			} else if okBefore && okAfter {
				r.Partial = true
			}
		}
	}
	var all histogram
	routes := map[routeKey]*RouteSummary{}
	routeHist := map[routeKey]histogram{}
	for key, end := range last.series {
		begin, exists := first.series[key]
		if !exists {
			if first.partial {
				r.Partial = true
				continue
			}
			begin = histogram{start: end.start, bounds: end.bounds, buckets: make([]uint64, len(end.buckets))}
		}
		delta, valid := histogramDelta(begin, end)
		if !valid {
			r.Partial = true
			continue
		}
		count := delta.count
		if count == 0 {
			continue
		}
		row := Row{Route: key.route, Method: key.method, Status: key.status, Outcome: key.outcome, Job: key.job, Count: count, P95Millis: percentile95(delta)}
		if key.kind == "http.server.request.duration" {
			r.Requests += count
			if key.status >= 500 {
				r.Errors += count
			} else if key.status >= 400 {
				r.ClientErrors += count
			}
			if !mergeHistogram(&all, delta) {
				r.Partial = true
			}
			route := routeKey{key.method, key.route}
			if routes[route] == nil {
				routes[route] = &RouteSummary{Method: key.method, Route: key.route}
			}
			routes[route].Count += count
			if key.status >= 500 {
				routes[route].Errors += count
			}
			merged := routeHist[route]
			if !mergeHistogram(&merged, delta) {
				r.Partial = true
			}
			routeHist[route] = merged
			r.HTTP = append(r.HTTP, row)
		} else if key.kind == "dependency.request.duration" {
			r.Dependencies = append(r.Dependencies, DependencyRow{Name: key.route, Outcome: key.outcome, Count: count, P95Millis: row.P95Millis})
		} else if key.kind == "job.execution.duration" {
			r.Jobs = append(r.Jobs, row)
		} else {
			r.Queries = append(r.Queries, row)
		}
	}
	r.P95Millis = percentile95(all)
	for key, route := range routes {
		route.P95Millis = percentile95(routeHist[key])
		r.Routes = append(r.Routes, *route)
	}
	sort.Slice(r.Routes, func(i, j int) bool {
		a, b := r.Routes[i], r.Routes[j]
		if a.P95Millis == nil || b.P95Millis == nil {
			if (a.P95Millis == nil) != (b.P95Millis == nil) {
				return a.P95Millis == nil
			}
		} else if *a.P95Millis != *b.P95Millis {
			return *a.P95Millis > *b.P95Millis
		}
		if a.Method != b.Method {
			return a.Method < b.Method
		}
		return a.Route < b.Route
	})
	if len(r.Routes) > 10 {
		// Retain the slowest routes and the routes with the highest error rate.
		byErrors := append([]RouteSummary(nil), r.Routes...)
		sort.SliceStable(byErrors, func(i, j int) bool {
			a, b := byErrors[i], byErrors[j]
			ra, rb := float64(a.Errors)/float64(a.Count), float64(b.Errors)/float64(b.Count)
			if ra != rb {
				return ra > rb
			}
			return a.Count > b.Count
		})
		selected := append([]RouteSummary(nil), r.Routes[:10]...)
		seen := map[routeKey]bool{}
		for _, route := range selected {
			seen[routeKey{route.Method, route.Route}] = true
		}
		for _, route := range byErrors[:10] {
			key := routeKey{route.Method, route.Route}
			if route.Errors > 0 && !seen[key] {
				selected = append(selected, route)
			}
		}
		r.Routes = selected
	}
	less := func(rows []Row, i, j int) bool {
		if rows[i].Count != rows[j].Count {
			return rows[i].Count > rows[j].Count
		}
		if rows[i].Route != rows[j].Route {
			return rows[i].Route < rows[j].Route
		}
		if rows[i].Method != rows[j].Method {
			return rows[i].Method < rows[j].Method
		}
		if rows[i].Status != rows[j].Status {
			return rows[i].Status < rows[j].Status
		}
		if rows[i].Job != rows[j].Job {
			return rows[i].Job < rows[j].Job
		}
		return rows[i].Outcome < rows[j].Outcome
	}
	sort.Slice(r.HTTP, func(i, j int) bool { return less(r.HTTP, i, j) })
	sort.Slice(r.Queries, func(i, j int) bool { return less(r.Queries, i, j) })
	sort.Slice(r.Jobs, func(i, j int) bool { return less(r.Jobs, i, j) })
	sort.Slice(r.Dependencies, func(i, j int) bool {
		if r.Dependencies[i].Name != r.Dependencies[j].Name {
			return r.Dependencies[i].Name < r.Dependencies[j].Name
		}
		return r.Dependencies[i].Outcome < r.Dependencies[j].Outcome
	})
	if len(r.HTTP) > 100 {
		r.HTTP = r.HTTP[:100]
		r.Truncated = true
	}
	if len(r.Queries) > 100 {
		r.Queries = r.Queries[:100]
		r.Truncated = true
	}
	return r
}
