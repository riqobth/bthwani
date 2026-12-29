package notifications

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/notifications/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validOrderAttentionNotification(n httpapi.OrderAttentionNotification) bool {
	return httpapi.ValidSafeID(n.Id) && httpapi.ValidSafeID(n.OrderId) && httpapi.ValidSafeID(n.StoreId) &&
		(n.PolicyVersion == nil || httpapi.ValidSafeID(*n.PolicyVersion)) && !n.DueAt.IsZero() && !n.CreatedAt.IsZero() &&
		((string(n.Kind) == "store_reminder" && n.PolicyVersion != nil) || string(n.Kind) == "pickup_ready")
}

func (a *Notifications) listOrderAttention(w http.ResponseWriter, r *http.Request, store *int64, before *int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if len(r.URL.Query()["before"]) > 1 || (store != nil && !httpapi.ValidSafeID(*store)) || (before != nil && !httpapi.ValidSafeID(*before)) {
		httpapi.WriteError(w, 400)
		return
	}
	number := func(n *int64) pgtype.Int8 {
		if n == nil {
			return pgtype.Int8{}
		}
		return pgtype.Int8{Int64: *n, Valid: true}
	}
	raw, err := a.queries.ListOrderAttentionNotifications(r.Context(), queries.ListOrderAttentionNotificationsParams{
		Subject: basketSubject(subject), StoreID: number(store), BeforeID: number(before)})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var page httpapi.OrderAttentionNotificationPage
		if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 20 || (page.More && len(page.Items) != 20) {
			return false
		}
		for i, n := range page.Items {
			if !validOrderAttentionNotification(n) || (store == nil && string(n.Kind) != "pickup_ready") ||
				(store != nil && (n.StoreId != *store || string(n.Kind) != "store_reminder")) ||
				(before != nil && n.Id >= *before) || (i > 0 && page.Items[i-1].Id <= n.Id) {
				return false
			}
		}
		return true
	})
}

func (a *Notifications) ListCustomerOrderAttentionNotifications(w http.ResponseWriter, r *http.Request, p httpapi.ListCustomerOrderAttentionNotificationsParams) {
	a.listOrderAttention(w, r, nil, p.Before)
}
func (a *Notifications) ListMerchantOrderAttentionNotifications(w http.ResponseWriter, r *http.Request, store int64, p httpapi.ListMerchantOrderAttentionNotificationsParams) {
	a.listOrderAttention(w, r, &store, p.Before)
}

func (a *Notifications) readOrderAttention(w http.ResponseWriter, r *http.Request, store *int64, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || (store != nil && !httpapi.ValidSafeID(*store)) {
		httpapi.WriteError(w, 400)
		return
	}
	var storeID pgtype.Int8
	if store != nil {
		storeID = pgtype.Int8{Int64: *store, Valid: true}
	}
	raw, err := a.queries.ReadOrderAttentionNotification(r.Context(), queries.ReadOrderAttentionNotificationParams{
		Subject: basketSubject(subject), StoreID: storeID, Target: id})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var n httpapi.OrderAttentionNotification
		return json.Unmarshal(raw, &n) == nil && validOrderAttentionNotification(n) && n.Id == id && n.Read &&
			((store == nil && string(n.Kind) == "pickup_ready") || (store != nil && n.StoreId == *store && string(n.Kind) == "store_reminder"))
	})
}
func (a *Notifications) ReadCustomerOrderAttentionNotification(w http.ResponseWriter, r *http.Request, id int64) {
	a.readOrderAttention(w, r, nil, id)
}
func (a *Notifications) ReadMerchantOrderAttentionNotification(w http.ResponseWriter, r *http.Request, store, id int64) {
	a.readOrderAttention(w, r, &store, id)
}
