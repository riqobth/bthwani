package notifications

import (
	"context"
	"encoding/json"
	"log/slog"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/notifications/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/platform/observability"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validOfferAlert(a httpapi.OfferAlert) bool {
	return httpapi.ValidSafeID(a.ItemId) && httpapi.ValidSafeID(a.StoreId) &&
		httpapi.ValidTextField(a.Title, 243) && (!a.Notified || a.Subscribed) && (!a.Read || a.Notified)
}

func writeNotificationResult(w http.ResponseWriter, raw []byte, err error, valid func([]byte) bool) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400", "404", "409":
		status := map[string]int{"400": 400, "404": 404, "409": 409}[string(raw)]
		httpapi.WriteError(w, status)
		return
	}
	if !valid(raw) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func (a *Notifications) offerAlert(w http.ResponseWriter, r *http.Request, id int64, desired pgtype.Bool, read bool) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OfferAlert(r.Context(), queries.OfferAlertParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Desired: desired, MarkRead: read,
	})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var alert httpapi.OfferAlert
		return json.Unmarshal(raw, &alert) == nil && validOfferAlert(alert) && alert.ItemId == id &&
			(!desired.Valid || alert.Subscribed == desired.Bool) && (!read || alert.Read)
	})
}

func (a *Notifications) GetOfferAlert(w http.ResponseWriter, r *http.Request, id int64) {
	a.offerAlert(w, r, id, pgtype.Bool{}, false)
}

func (a *Notifications) SaveOfferAlert(w http.ResponseWriter, r *http.Request, id int64) {
	a.offerAlert(w, r, id, pgtype.Bool{Bool: true, Valid: true}, false)
}

func (a *Notifications) RemoveOfferAlert(w http.ResponseWriter, r *http.Request, id int64) {
	a.offerAlert(w, r, id, pgtype.Bool{Bool: false, Valid: true}, false)
}

func (a *Notifications) ReadOfferAlert(w http.ResponseWriter, r *http.Request, id int64) {
	a.offerAlert(w, r, id, pgtype.Bool{}, true)
}

func (a *Notifications) ListOfferAlerts(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.OfferAlertList(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var alerts httpapi.OfferAlertList
		if json.Unmarshal(raw, &alerts) != nil || alerts == nil || len(alerts) > 100 {
			return false
		}
		for i, alert := range alerts {
			if !validOfferAlert(alert) || !alert.Subscribed || (i > 0 && alerts[i-1].ItemId <= alert.ItemId) {
				return false
			}
		}
		return true
	})
}

// RunOfferAlertReconciliation processes durable signals in bounded transactions.
// A failed item is retried without blocking other offers.
func (a *Notifications) RunOfferAlertReconciliation(ctx context.Context) {
	ticker := time.NewTicker(15 * time.Second)
	defer ticker.Stop()
	idle := time.NewTicker(time.Second)
	defer idle.Stop()
	var cursor int64
	scanning := true
	for ctx.Err() == nil {
		select {
		case <-ticker.C:
			if !scanning {
				cursor, scanning = 0, true
			}
		default:
		}
		if scanning {
			pageCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
			items, err := a.queries.NextOfferAlertItems(pageCtx, cursor)
			cancel()
			if err != nil {
				if ctx.Err() == nil {
					slog.Warn("offer alert scan failed")
				}
				scanning = false
			} else {
				for _, item := range items {
					cursor = item
					itemCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
					finish := observability.StartJob(itemCtx)
					err := a.queries.ReconcileOfferAlert(itemCtx, item)
					finish(err)
					cancel()
					if err != nil && ctx.Err() == nil {
						slog.Warn("offer alert reconciliation failed", "item_id", item)
					}
				}
				scanning = len(items) == 50
			}
		}
		pageCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
		events, err := a.queries.NextOfferAlertEvents(pageCtx)
		cancel()
		worked := false
		if err != nil && ctx.Err() == nil {
			slog.Warn("offer alert event scan failed")
		}
		for _, event := range events {
			eventCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
			finish := observability.StartJob(eventCtx)
			processed, err := a.queries.ProcessOfferAlertEvent(eventCtx, event)
			finish(err)
			cancel()
			if err != nil {
				retryCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
				retryErr := a.queries.DeferOfferAlertEvent(retryCtx, event)
				cancel()
				if ctx.Err() == nil {
					slog.Warn("offer alert event failed", "event_id", event, "retry_scheduled", retryErr == nil)
				}
			}
			worked = worked || processed
		}
		if !worked && !scanning {
			select {
			case <-ctx.Done():
				return
			case <-idle.C:
			case <-ticker.C:
				cursor, scanning = 0, true
			}
		}
	}
}
