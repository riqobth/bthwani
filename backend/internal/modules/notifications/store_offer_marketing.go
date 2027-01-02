package notifications

import (
	"context"
	"encoding/json"
	"log/slog"
	"net/http"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/notifications/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/platform/observability"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validStoreOfferMessage(m httpapi.StoreOfferMessage) bool {
	return httpapi.ValidSafeID(m.ItemId) && httpapi.ValidSafeID(m.StoreId) &&
		httpapi.ValidTextField(m.StoreName, 100) && httpapi.ValidTextField(m.Title, 243) && !m.DeliveredAt.IsZero()
}

func (a *Notifications) storeOfferFollow(w http.ResponseWriter, r *http.Request, id int64, desired pgtype.Bool) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreOfferFollow(r.Context(), queries.StoreOfferFollowParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Desired: desired})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var state httpapi.StoreOfferFollow
		return json.Unmarshal(raw, &state) == nil && state.StoreId == id &&
			(!desired.Valid || state.Following == desired.Bool) && (!state.Following || state.Published || desired.Bool == false)
	})
}

func (a *Notifications) GetStoreOfferFollow(w http.ResponseWriter, r *http.Request, id int64) {
	a.storeOfferFollow(w, r, id, pgtype.Bool{})
}
func (a *Notifications) FollowStoreOffers(w http.ResponseWriter, r *http.Request, id int64) {
	a.storeOfferFollow(w, r, id, pgtype.Bool{Bool: true, Valid: true})
}
func (a *Notifications) UnfollowStoreOffers(w http.ResponseWriter, r *http.Request, id int64) {
	a.storeOfferFollow(w, r, id, pgtype.Bool{Bool: false, Valid: true})
}

func (a *Notifications) ListFollowedOfferStores(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.FollowedOfferStores(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var list httpapi.FollowedOfferStoreList
		if json.Unmarshal(raw, &list) != nil || list == nil || len(list) > 100 {
			return false
		}
		for i, store := range list {
			if !httpapi.ValidSafeID(store.StoreId) || !httpapi.ValidTextField(store.Name, 100) ||
				(i > 0 && list[i-1].StoreId <= store.StoreId) {
				return false
			}
		}
		return true
	})
}

func (a *Notifications) ListStoreOfferInbox(w http.ResponseWriter, r *http.Request, params httpapi.ListStoreOfferInboxParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var before pgtype.Int8
	values := r.URL.Query()["before"]
	if len(values) > 1 || (len(values) == 1 && (params.Before == nil ||
		strconv.FormatInt(*params.Before, 10) != values[0] || !httpapi.ValidSafeID(*params.Before))) {
		httpapi.WriteError(w, 400)
		return
	}
	if params.Before != nil {
		before = pgtype.Int8{Int64: *params.Before, Valid: true}
	}
	raw, err := a.queries.StoreOfferInbox(r.Context(), queries.StoreOfferInboxParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeItem: before})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var page httpapi.StoreOfferInboxPage
		if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 50 ||
			(page.More && len(page.Items) != 50) || page.UnreadCount < 0 || page.UnreadCount > 9007199254740991 {
			return false
		}
		var unread int64
		for i, message := range page.Items {
			if !validStoreOfferMessage(message) || (params.Before != nil && message.ItemId == *params.Before) ||
				(i > 0 && (page.Items[i-1].DeliveredAt.Before(message.DeliveredAt) ||
					(page.Items[i-1].DeliveredAt.Equal(message.DeliveredAt) && page.Items[i-1].ItemId <= message.ItemId))) {
				return false
			}
			if !message.Read {
				unread++
			}
		}
		return unread <= page.UnreadCount
	})
}

func (a *Notifications) ReadStoreOfferMessage(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadStoreOfferMessage(r.Context(), queries.ReadStoreOfferMessageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var message httpapi.StoreOfferMessage
		return json.Unmarshal(raw, &message) == nil && validStoreOfferMessage(message) && message.ItemId == id && message.Read
	})
}

// RunStoreOfferMarketing processes durable publication and delivery work in bounded batches.
func (a *Notifications) RunStoreOfferMarketing(ctx context.Context) {
	idle := time.NewTicker(time.Second)
	defer idle.Stop()
	for ctx.Err() == nil {
		pageCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
		events, err := a.queries.NextStoreOfferEvents(pageCtx)
		cancel()
		worked := false
		if err != nil && ctx.Err() == nil {
			slog.Warn("Store offer publication scan failed")
		}
		for _, event := range events {
			eventCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
			finish := observability.StartJob(eventCtx)
			processed, err := a.queries.FanoutStoreOffer(eventCtx, event)
			finish(err)
			cancel()
			if err != nil {
				retryCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
				retryErr := a.queries.DeferStoreOfferEvent(retryCtx, event)
				cancel()
				if ctx.Err() == nil {
					slog.Warn("Store offer fan-out failed", "item_id", event, "retry_scheduled", retryErr == nil)
				}
			}
			worked = worked || processed
		}
		pageCtx, cancel = context.WithTimeout(ctx, 5*time.Second)
		messages, err := a.queries.NextStoreOfferMessages(pageCtx)
		cancel()
		if err != nil && ctx.Err() == nil {
			slog.Warn("Store offer delivery scan failed")
		}
		for _, message := range messages {
			args := queries.ProcessStoreOfferMessageParams{CustomerID: message.CustomerID, ItemID: message.ItemID}
			messageCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
			finish := observability.StartJob(messageCtx)
			processed, err := a.queries.ProcessStoreOfferMessage(messageCtx, args)
			finish(err)
			cancel()
			if err != nil {
				retryCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
				retryErr := a.queries.DeferStoreOfferMessage(retryCtx, queries.DeferStoreOfferMessageParams{
					CustomerID: message.CustomerID, ItemID: message.ItemID})
				cancel()
				if ctx.Err() == nil {
					slog.Warn("Store offer delivery failed", "item_id", message.ItemID, "retry_scheduled", retryErr == nil)
				}
			}
			worked = worked || processed
		}
		if !worked {
			select {
			case <-ctx.Done():
				return
			case <-idle.C:
			}
		}
	}
}
