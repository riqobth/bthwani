package finance

import (
	"context"
	"log/slog"
	"time"

	"github.com/riqobth/bthwani/backend/internal/platform/observability"

	"github.com/jackc/pgx/v5/pgxpool"
)

// RunDailyProviderReconciliation runs the current Aden day on startup and at
// midnight. The database owns the daily receipt and serializes other instances.
func RunDailyProviderReconciliation(ctx context.Context, db *pgxpool.Pool) {
	runDailyProviderReconciliation(ctx, func(ctx context.Context, now time.Time) error {
		_, err := RunScheduledDailyReconciliation(ctx, db, now)
		return err
	})
}

func providerReconciliationWait(attempt, now time.Time, failed bool) time.Duration {
	local := attempt.In(adenLocation)
	next := time.Date(local.Year(), local.Month(), local.Day()+1, 0, 0, 0, 0, adenLocation)
	wait := max(time.Duration(0), next.Sub(now))
	if failed {
		wait = min(wait, time.Minute)
	}
	return wait
}

func runDailyProviderReconciliation(ctx context.Context, run func(context.Context, time.Time) error) {
	for ctx.Err() == nil {
		now := time.Now()
		runCtx, cancel := context.WithTimeout(ctx, 30*time.Second)
		finish := observability.StartJob(runCtx)
		err := run(runCtx, now)
		finish(err)
		cancel()
		if ctx.Err() != nil {
			return
		}
		if err != nil {
			slog.Warn("daily provider reconciliation failed")
		}
		timer := time.NewTimer(providerReconciliationWait(now, time.Now(), err != nil))
		select {
		case <-ctx.Done():
			timer.Stop()
			return
		case <-timer.C:
		}
	}
}
