package observability

import (
	"context"
	"os"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

func TestWebhookQueueHistoryDistinguishesEmptyAndUnavailable(t *testing.T) {
	start := time.Now().UTC()
	age := 42.0
	first := sample{at: start, series: map[seriesKey]histogram{}}
	empty := sample{at: start.Add(sampleInterval), series: map[seriesKey]histogram{}, webhookQueue: &WebhookQueueSnapshot{}}
	due := sample{at: start.Add(2 * sampleInterval), series: map[seriesKey]histogram{}, webhookQueue: &WebhookQueueSnapshot{OldestDueSeconds: &age}}
	missing := interval(empty, sample{at: start.Add(2 * sampleInterval)}, 2*sampleInterval)
	noWork := interval(first, empty, 2*sampleInterval)
	withWork := interval(empty, due, 2*sampleInterval)
	if missing.WebhookQueueAvailable || !noWork.WebhookQueueAvailable || noWork.WebhookOldestDueSeconds != nil ||
		!withWork.WebhookQueueAvailable || withWork.WebhookOldestDueSeconds == nil || *withWork.WebhookOldestDueSeconds != age {
		t.Fatal("queue availability and age were conflated")
	}
	h := History{samples: []sample{first, empty, due}}
	if report := h.Report(time.Minute, due.at); report.WebhookQueue == nil || report.WebhookQueue.OldestDueSeconds == nil || *report.WebhookQueue.OldestDueSeconds != age {
		t.Fatal("latest queue observation missing")
	}
}

func TestPostgresWindowsDetectResetEvictionAndGaps(t *testing.T) {
	first := &postgresSnapshot{Reset: "epoch", Dealloc: 2, Families: []StatementFamily{{"commerce", 10, 25}}}
	last := &postgresSnapshot{Reset: "epoch", Dealloc: 2, Families: []StatementFamily{{"commerce", 13, 40}, {"identity", 1, 2}},
		Waits: []DatabaseWait{{"Lock", 1}}}
	state, rows, waits := postgresWindow(first, last, true)
	if state != "available" || len(rows) != 2 || rows[0].Calls != 3 || rows[0].Millis != 15 || len(waits) != 1 {
		t.Fatalf("unexpected window %s %+v %+v", state, rows, waits)
	}
	for _, invalid := range []*postgresSnapshot{
		{Reset: "new", Dealloc: 2},
		{Reset: "epoch", Dealloc: 3},
		{Reset: "epoch", Dealloc: 2, Families: []StatementFamily{{"commerce", 1, 1}}},
		{Reset: "epoch", Dealloc: 2},
	} {
		state, rows, _ = postgresWindow(first, invalid, true)
		if state != "partial" || len(rows) != 0 {
			t.Fatal("invalid window accepted")
		}
	}
	state, rows, _ = postgresWindow(first, last, false)
	if state != "partial" || len(rows) != 0 {
		t.Fatal("missing sample accepted")
	}
	state, _, _ = postgresWindow(first, nil, true)
	if state != "unavailable" {
		t.Fatal("missing collector accepted")
	}
}

func TestRestrictedPostgresCollectorLocal(t *testing.T) {
	dsn := os.Getenv("BTHWANI_TEST_DIAGNOSTICS_DSN")
	if dsn == "" {
		t.Skip("local synthetic collector not configured")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	config, err := pgxpool.ParseConfig(dsn)
	if err != nil || config.ConnConfig.Host != "127.0.0.1" || config.ConnConfig.Database != "stores" ||
		config.ConnConfig.User != "platform_diagnostics" || len(config.ConnConfig.Fallbacks) != 0 {
		t.Fatal("isolated restricted local collector required")
	}
	config.MaxConns = 1
	pool, err := pgxpool.NewWithConfig(ctx, config)
	if err != nil {
		t.Fatal("collector configuration failed")
	}
	defer pool.Close()
	var readOnly string
	if err := pool.QueryRow(ctx, "SELECT current_setting('transaction_read_only')").Scan(&readOnly); err != nil || readOnly != "on" {
		t.Fatal("collector transaction is not read-only")
	}
	s, err := readPostgres(ctx, pool)
	if err != nil || s.Reset == "" || len(s.Families) == 0 {
		t.Fatal("restricted collector did not return local statement aggregates")
	}
	if _, err := readWebhookQueue(ctx, pool); err != nil {
		t.Fatal("restricted webhook queue collector failed")
	}
	if _, err = pool.Exec(ctx, "SELECT 1 FROM identity.platform_observability_grants"); err == nil {
		t.Fatal("collector unexpectedly accessed identity grants")
	}
	if _, err = pool.Exec(ctx, "SELECT payload FROM developer.webhook_deliveries LIMIT 1"); err == nil {
		t.Fatal("collector unexpectedly accessed webhook payloads")
	}
}
