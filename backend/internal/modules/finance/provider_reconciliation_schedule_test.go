package finance

import (
	"context"
	"testing"
	"time"
)

func TestProviderReconciliationWait(t *testing.T) {
	before := time.Date(2026, 12, 31, 20, 59, 30, 0, time.UTC)
	after := before.Add(time.Minute)
	for _, tc := range []struct {
		name   string
		now    time.Time
		failed bool
		want   time.Duration
	}{
		{"aden midnight", before, false, 30 * time.Second},
		{"retry capped at midnight", before, true, 30 * time.Second},
		{"retry after failure", before.Add(-time.Hour), true, time.Minute},
		{"run crossed midnight", after, false, 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := providerReconciliationWait(before, tc.now, tc.failed); got != tc.want {
				t.Fatalf("wait = %v, want %v", got, tc.want)
			}
		})
	}
}

func TestDailyProviderReconciliationStopsOnCancellation(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	calls := 0
	runDailyProviderReconciliation(ctx, func(runCtx context.Context, _ time.Time) error {
		calls++
		if _, ok := runCtx.Deadline(); !ok {
			t.Fatal("run has no deadline")
		}
		cancel()
		return nil
	})
	if calls != 1 {
		t.Fatalf("calls = %d, want 1", calls)
	}
}
