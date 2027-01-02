package observability

import (
	"context"
	"encoding/json"
	"errors"
	"math"
	"sort"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

type StatementFamily struct {
	Family string  `json:"family"`
	Calls  int64   `json:"calls"`
	Millis float64 `json:"millis"`
}

type DatabaseWait struct {
	Category    string `json:"category"`
	Connections int64  `json:"connections"`
}

// A nil snapshot means collection failed. A nil age means no delivery was due.
type WebhookQueueSnapshot struct {
	OldestDueSeconds *float64 `json:"oldestDueSeconds"`
}

func readWebhookQueue(ctx context.Context, pool *pgxpool.Pool) (*WebhookQueueSnapshot, error) {
	ctx, cancel := context.WithTimeout(ctx, 1500*time.Millisecond)
	defer cancel()
	var age *float64
	if err := pool.QueryRow(ctx, "SELECT platform.webhook_queue_diagnostics()").Scan(&age); err != nil {
		return nil, errors.New("webhook queue diagnostics unavailable")
	}
	if age != nil && (*age < 0 || math.IsNaN(*age) || math.IsInf(*age, 0)) {
		return nil, errors.New("invalid webhook queue age")
	}
	return &WebhookQueueSnapshot{OldestDueSeconds: age}, nil
}

type postgresSnapshot struct {
	Reset    string            `json:"reset"`
	Dealloc  int64             `json:"dealloc"`
	Families []StatementFamily `json:"families"`
	Waits    []DatabaseWait    `json:"waits"`
}

func validFamily(name string) bool {
	switch name {
	case "commerce", "finance", "catalog", "transport", "identity", "other":
		return true
	}
	return false
}

func validWait(name string) bool {
	switch name {
	case "Lock", "IO", "LWLock", "Client", "Timeout", "Other":
		return true
	}
	return false
}

func readPostgres(ctx context.Context, pool *pgxpool.Pool) (*postgresSnapshot, error) {
	ctx, cancel := context.WithTimeout(ctx, 1500*time.Millisecond)
	defer cancel()
	var data []byte
	if err := pool.QueryRow(ctx, "SELECT platform.postgres_diagnostics()").Scan(&data); err != nil {
		return nil, errors.New("postgres diagnostics unavailable")
	}
	var s postgresSnapshot
	if json.Unmarshal(data, &s) != nil || s.Reset == "" || s.Dealloc < 0 || len(s.Families) > 6 || len(s.Waits) > 6 {
		return nil, errors.New("invalid postgres diagnostics")
	}
	seen := map[string]bool{}
	for _, f := range s.Families {
		if !validFamily(f.Family) || seen[f.Family] || f.Calls < 0 || f.Millis < 0 || math.IsNaN(f.Millis) || math.IsInf(f.Millis, 0) {
			return nil, errors.New("invalid postgres family")
		}
		seen[f.Family] = true
	}
	for _, w := range s.Waits {
		if !validWait(w.Category) || w.Connections < 0 {
			return nil, errors.New("invalid postgres wait")
		}
	}
	return &s, nil
}

func (h *History) collectPostgres(ctx context.Context, pool *pgxpool.Pool) {
	if pool == nil {
		return
	}
	s, err := readPostgres(ctx, pool)
	queue, _ := readWebhookQueue(ctx, pool)
	h.mu.Lock()
	defer h.mu.Unlock()
	if len(h.samples) == 0 || h.failed {
		return
	}
	if err != nil {
		s = nil
	}
	h.samples[len(h.samples)-1].postgres = s
	h.samples[len(h.samples)-1].webhookQueue = queue
	if n := len(h.archive); n > 0 && h.archive[n-1].at.Equal(h.samples[len(h.samples)-1].at) {
		h.archive[n-1].postgres = s
		h.archive[n-1].webhookQueue = queue
	}
}

func postgresWindow(first, last *postgresSnapshot, complete bool) (string, []StatementFamily, []DatabaseWait) {
	families := []StatementFamily{}
	waits := []DatabaseWait{}
	if last == nil {
		return "unavailable", families, waits
	}
	waits = append(waits, last.Waits...)
	if first == nil || !complete || first.Reset != last.Reset || first.Dealloc != last.Dealloc {
		return "partial", families, waits
	}
	previous := map[string]StatementFamily{}
	for _, f := range first.Families {
		previous[f.Family] = f
	}
	for _, f := range last.Families {
		before := previous[f.Family]
		if f.Calls < before.Calls || f.Millis < before.Millis {
			return "partial", []StatementFamily{}, waits
		}
		f.Calls -= before.Calls
		f.Millis -= before.Millis
		if f.Calls > 0 {
			families = append(families, f)
		}
		delete(previous, f.Family)
	}
	if len(previous) > 0 {
		return "partial", []StatementFamily{}, waits
	}
	sort.Slice(families, func(i, j int) bool { return families[i].Millis > families[j].Millis })
	sort.Slice(waits, func(i, j int) bool { return waits[i].Connections > waits[j].Connections })
	return "available", families, waits
}
