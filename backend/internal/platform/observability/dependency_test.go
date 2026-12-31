package observability

import (
	"context"
	"errors"
	"io"
	"net/http"
	"strings"
	"testing"
	"time"
)

type dependencyTransport func(*http.Request) (*http.Response, error)

func (f dependencyTransport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func TestDependencyPreservesClientAndProjectsBoundedOutcomes(t *testing.T) {
	metrics, err := New()
	if err != nil {
		t.Fatal(err)
	}
	defer metrics.Shutdown(context.Background())
	history := &History{}
	history.collect(context.Background(), metrics)
	ctx := context.WithValue(context.Background(), metricsKey{}, metrics)
	client := &http.Client{Transport: dependencyTransport(func(r *http.Request) (*http.Response, error) {
		switch r.URL.Path {
		case "/timeout":
			return nil, context.DeadlineExceeded
		case "/cancel":
			return nil, context.Canceled
		case "/error":
			return &http.Response{StatusCode: 503, Body: io.NopCloser(strings.NewReader("unavailable"))}, nil
		default:
			return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader("private"))}, nil
		}
	})}
	for _, path := range []string{"/success", "/error", "/timeout", "/cancel"} {
		req, err := http.NewRequestWithContext(ctx, "GET", "http://example.test"+path+"?secret=private", nil)
		if err != nil {
			t.Fatal(err)
		}
		req.Header.Set("Authorization", "private")
		response, err := DoDependency(client, req, IdentityProvider)
		switch path {
		case "/timeout":
			if !errors.Is(err, context.DeadlineExceeded) {
				t.Fatal("timeout was changed")
			}
		case "/cancel":
			if !errors.Is(err, context.Canceled) {
				t.Fatal("cancellation was changed")
			}
		default:
			if err != nil || response == nil {
				t.Fatal("response was changed")
			}
			response.Body.Close()
		}
	}
	req, err := http.NewRequestWithContext(ctx, "GET", "http://example.test/success", nil)
	if err != nil {
		t.Fatal(err)
	}
	response, err := DoDependency(client, req, Dependency("private"))
	if err != nil {
		t.Fatal(err)
	}
	response.Body.Close()
	history.collect(context.Background(), metrics)
	report := history.Report(time.Minute, time.Now())
	if len(report.Dependencies) != 4 || len(report.Timeline) != 1 ||
		report.Timeline[0].Dependencies != 4 || report.Timeline[0].DependencyErrors != 3 ||
		report.Timeline[0].DependencyP95Millis == nil {
		t.Fatalf("unexpected dependency projection %+v", report)
	}
	for _, row := range report.Dependencies {
		if row.Name != string(IdentityProvider) || row.Count != 1 {
			t.Fatalf("unexpected dependency label %+v", row)
		}
	}
}
