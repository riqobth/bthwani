package observability

import (
	"context"
	"errors"
	"testing"
	"time"

	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"
)

func TestJobMetricsClassifyBoundedWorkAndProjectHistory(t *testing.T) {
	metrics, err := New()
	if err != nil {
		t.Fatal(err)
	}
	defer metrics.Shutdown(context.Background())
	history := &History{}
	history.collect(context.Background(), metrics)
	ctx := WithJob(context.Background(), OrderAttention, metrics)
	for _, failure := range []error{nil, context.DeadlineExceeded, context.Canceled, errors.New("private")} {
		finish := StartJob(ctx)
		finish(failure)
	}
	StartJob(WithJob(context.Background(), Job("private"), metrics))(nil)
	StartJob(WithJob(context.Background(), OfferAlerts, nil))(nil)
	snapshot, err := metrics.Snapshot(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	counts := map[string]uint64{}
	for _, scope := range snapshot.ScopeMetrics {
		for _, measurement := range scope.Metrics {
			if measurement.Name != "job.execution.duration" {
				continue
			}
			for _, point := range measurement.Data.(metricdata.Histogram[float64]).DataPoints {
				job, _ := point.Attributes.Value(attribute.Key("job"))
				outcome, _ := point.Attributes.Value(attribute.Key("outcome"))
				if job.AsString() != string(OrderAttention) || point.Attributes.Len() != 2 {
					t.Fatal("unexpected job labels")
				}
				counts[outcome.AsString()] += point.Count
			}
		}
	}
	if counts["success"] != 1 || counts["timeout"] != 1 || counts["cancelled"] != 1 || counts["error"] != 1 || len(counts) != 4 {
		t.Fatalf("unexpected outcomes %v", counts)
	}
	history.collect(context.Background(), metrics)
	report := history.Report(time.Minute, time.Now())
	if len(report.Jobs) != 4 || len(report.Timeline) != 1 || report.Timeline[0].Jobs != 4 ||
		report.Timeline[0].JobErrors != 3 || report.Timeline[0].JobP95Millis == nil {
		t.Fatalf("unexpected job report %+v", report)
	}
}
