package notifications

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestFCMResponseClassification(t *testing.T) {
	cases := []struct {
		status               int
		body, after, outcome string
		delay                time.Duration
	}{
		{200, `{"name":"projects/example/messages/123"}`, "", "accepted", 0},
		{200, `{}`, "", "retry", 0},
		{404, `{"error":{"details":[{"errorCode":"UNREGISTERED"}]}}`, "", "invalid", 0},
		{404, `{}`, "", "rejected", 0},
		{400, `{}`, "", "rejected", 0},
		{401, `{}`, "", "rejected", 0},
		{403, `{}`, "", "rejected", 0},
		{429, `{}`, "120", "retry", 120 * time.Second},
		{503, `{}`, "90", "retry", 90 * time.Second},
		{500, `{}`, "nonsense", "retry", 0},
	}
	for _, tc := range cases {
		t.Run(fmt.Sprintf("%d_%s", tc.status, tc.outcome), func(t *testing.T) {
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.Method != http.MethodPost {
					t.Errorf("method %s", r.Method)
				}
				if tc.after != "" {
					w.Header().Set("Retry-After", tc.after)
				}
				w.WriteHeader(tc.status)
				_, _ = fmt.Fprint(w, tc.body)
			}))
			defer server.Close()
			got := (&FCM{endpoint: server.URL, client: server.Client()}).send(context.Background(), "synthetic-token", 42)
			if got.outcome != tc.outcome || got.retryAfter != tc.delay {
				t.Fatalf("got %+v", got)
			}
		})
	}
}

func TestRetryDelay(t *testing.T) {
	for _, tc := range []struct {
		attempt   int32
		requested time.Duration
		quota     bool
		min, max  time.Duration
	}{
		{1, 0, false, 15 * time.Second, 23 * time.Second},
		{2, 0, false, 30 * time.Second, 45 * time.Second},
		{1, 0, true, 60 * time.Second, 90 * time.Second},
		{2, 120 * time.Second, true, 120 * time.Second, 180 * time.Second},
	} {
		for i := 0; i < 20; i++ {
			d := androidRetryDelay(tc.attempt, tc.requested, tc.quota)
			if d < tc.min || d > tc.max {
				t.Fatalf("delay %s outside %s..%s", d, tc.min, tc.max)
			}
		}
	}
}

func TestFCMUnknownOutcomeAndStableTag(t *testing.T) {
	var bodies []string
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, err := io.ReadAll(r.Body)
		if err != nil {
			t.Error(err)
			return
		}
		bodies = append(bodies, string(body))
		w.WriteHeader(http.StatusOK)
		_, _ = fmt.Fprint(w, `{"unexpected":true}`)
	}))
	client := server.Client()
	f := &FCM{endpoint: server.URL, client: client}
	for i := 0; i < 2; i++ {
		if got := f.send(context.Background(), "synthetic-token", 42); got.outcome != "retry" {
			t.Fatalf("unknown response %+v", got)
		}
	}
	server.Close()
	if len(bodies) != 2 || bodies[0] != bodies[1] || !strings.Contains(bodies[0], `"tag":"bthwani-order-42"`) {
		t.Fatalf("retry did not preserve notification identity")
	}
	if got := f.send(context.Background(), "synthetic-token", 42); got.outcome != "retry" {
		t.Fatalf("network failure %+v", got)
	}
}

func TestParseRetryAfter(t *testing.T) {
	now := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	for _, tc := range []struct {
		value string
		want  time.Duration
	}{
		{"120", 120 * time.Second},
		{now.Add(90 * time.Second).Format(http.TimeFormat), 90 * time.Second},
		{"99999", 2 * time.Hour},
		{"bad", 0},
		{"-1", 0},
	} {
		if got := parseRetryAfter(tc.value, now); got != tc.want {
			t.Errorf("%q got %s want %s", tc.value, got, tc.want)
		}
	}
}
