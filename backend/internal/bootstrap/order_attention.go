package bootstrap

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"time"

	"github.com/riqobth/bthwani/backend/internal/platform/observability"

	"github.com/jackc/pgx/v5/pgxpool"
)

type orderAttentionEvent struct {
	ID   int64  `json:"id"`
	Kind string `json:"kind"`
}

// Each order is reconciled in one transaction. Commerce locks the order before
// creating events, and the owning domains record their receipts before commit.
func reconcileOrderAttention(ctx context.Context, db *pgxpool.Pool, order int64) error {
	tx, err := db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(context.WithoutCancel(ctx))
	var raw []byte
	if err = tx.QueryRow(ctx, `SELECT commerce.evaluate_order_attention($1)`, order).Scan(&raw); err != nil {
		return err
	}
	var events []orderAttentionEvent
	if json.Unmarshal(raw, &events) != nil || events == nil {
		return errors.New("invalid order attention events")
	}
	for _, event := range events {
		if event.ID < 1 {
			return errors.New("invalid order attention event")
		}
		var query string
		switch event.Kind {
		case "store_reminder", "pickup_ready":
			query = `SELECT notifications.record_order_attention($1)`
		case "accept_escalation", "pickup_escalation":
			query = `SELECT support.record_order_attention($1)`
		default:
			return errors.New("unknown order attention event")
		}
		var recorded, finished bool
		if err = tx.QueryRow(ctx, query, event.ID).Scan(&recorded); err != nil {
			return err
		}
		if !recorded {
			return errors.New("order attention receipt rejected")
		}
		if err = tx.QueryRow(ctx, `SELECT commerce.finish_order_attention_event($1)`, event.ID).Scan(&finished); err != nil {
			return err
		}
		if !finished {
			return errors.New("order attention completion rejected")
		}
	}
	return tx.Commit(ctx)
}

func nextOrderAttentionOrders(ctx context.Context, db *pgxpool.Pool, cursor int64) ([]int64, error) {
	rows, err := db.Query(ctx, `SELECT commerce.next_order_attention_orders($1)`, cursor)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var ids []int64
	for rows.Next() {
		var id int64
		if err = rows.Scan(&id); err != nil {
			return nil, err
		}
		if id <= cursor {
			return nil, errors.New("unordered order attention scan")
		}
		ids = append(ids, id)
		cursor = id
	}
	return ids, rows.Err()
}

func runOrderAttentionReconciliation(ctx context.Context, db *pgxpool.Pool) {
	ticker := time.NewTicker(15 * time.Second)
	defer ticker.Stop()
	var cursor int64
	for ctx.Err() == nil {
		scanCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
		ids, err := nextOrderAttentionOrders(scanCtx, db, cursor)
		cancel()
		if err != nil {
			if ctx.Err() == nil {
				slog.Warn("order attention scan failed")
			}
		} else {
			for _, id := range ids {
				cursor = id
				itemCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
				finish := observability.StartJob(itemCtx)
				err := reconcileOrderAttention(itemCtx, db, id)
				finish(err)
				cancel()
				if err != nil && ctx.Err() == nil {
					slog.Warn("order attention reconciliation failed", "order_id", id)
				}
				if ctx.Err() != nil {
					return
				}
			}
			if len(ids) == 50 {
				continue
			}
			cursor = 0
		}
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}
