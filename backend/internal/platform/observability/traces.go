package observability

import (
	"context"
	"sync"
	"time"

	"go.opentelemetry.io/otel/attribute"
	sdktrace "go.opentelemetry.io/otel/sdk/trace"
	"go.opentelemetry.io/otel/trace"
)

const maxTraceSamples = 200
const maxPendingTraces = 256
const traceSampleRate = .05

type pendingTrace struct {
	created     time.Time
	queries     int
	queryMillis float64
	queryErrors int
}

type TraceSample struct {
	At          time.Time `json:"at"`
	Route       string    `json:"route"`
	Method      string    `json:"method"`
	Status      int       `json:"status"`
	Millis      float64   `json:"millis"`
	Queries     int       `json:"queries"`
	QueryMillis float64   `json:"queryMillis"`
	QueryErrors int       `json:"queryErrors"`
}

// traceStore only accepts the two locally created span types. It retains
// aggregate timings and route templates, never identifiers or span payloads.
type traceStore struct {
	mu      sync.Mutex
	pending map[trace.TraceID]*pendingTrace
	samples []TraceSample
	dropped uint64
}

func (*traceStore) OnStart(context.Context, sdktrace.ReadWriteSpan) {}
func (*traceStore) Shutdown(context.Context) error                  { return nil }
func (*traceStore) ForceFlush(context.Context) error                { return nil }

func spanAttribute(span sdktrace.ReadOnlySpan, key attribute.Key) attribute.Value {
	for _, item := range span.Attributes() {
		if item.Key == key {
			return item.Value
		}
	}
	return attribute.Value{}
}

func (s *traceStore) OnEnd(span sdktrace.ReadOnlySpan) {
	s.mu.Lock()
	defer s.mu.Unlock()
	id := span.SpanContext().TraceID()
	switch span.Name() {
	case "db.query":
		p := s.pending[id]
		if p == nil {
			if len(s.pending) >= maxPendingTraces {
				s.dropped++
				return
			}
			p = &pendingTrace{created: time.Now()}
			s.pending[id] = p
		}
		p.queries++
		p.queryMillis += float64(span.EndTime().Sub(span.StartTime())) / float64(time.Millisecond)
		if spanAttribute(span, "outcome").AsString() != "success" {
			p.queryErrors++
		}
	case "http.request":
		p := s.pending[id]
		delete(s.pending, id)
		sample := TraceSample{At: span.EndTime().UTC(), Route: spanAttribute(span, "http.route").AsString(),
			Method: spanAttribute(span, "http.request.method").AsString(),
			Status: int(spanAttribute(span, "http.response.status_code").AsInt64()),
			Millis: float64(span.EndTime().Sub(span.StartTime())) / float64(time.Millisecond)}
		if p != nil {
			sample.Queries = p.queries
			sample.QueryMillis = p.queryMillis
			sample.QueryErrors = p.queryErrors
		}
		if len(s.samples) == maxTraceSamples {
			copy(s.samples, s.samples[1:])
			s.samples = s.samples[:maxTraceSamples-1]
			s.dropped++
		}
		s.samples = append(s.samples, sample)
	}
}

func (s *traceStore) prune(now time.Time) {
	s.mu.Lock()
	defer s.mu.Unlock()
	cutoff := now.Add(-15 * time.Minute)
	keep := s.samples[:0]
	for _, sample := range s.samples {
		if !sample.At.Before(cutoff) {
			keep = append(keep, sample)
		}
	}
	s.samples = keep
	for id, p := range s.pending {
		if p.created.Before(cutoff) {
			delete(s.pending, id)
			s.dropped++
		}
	}
}

func (s *traceStore) snapshot(from, to time.Time) ([]TraceSample, uint64) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := []TraceSample{}
	for i := len(s.samples) - 1; i >= 0 && len(out) < 100; i-- {
		p := s.samples[i]
		if !p.At.Before(from) && !p.At.After(to) {
			out = append(out, p)
		}
	}
	return out, s.dropped
}
