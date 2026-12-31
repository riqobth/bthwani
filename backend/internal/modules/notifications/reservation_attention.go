package notifications

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/notifications/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a *Notifications) GetMerchantReservationAttention(w http.ResponseWriter, r *http.Request, store int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReservationAttention(r.Context(), queries.ReservationAttentionParams{
		Subject: basketSubject(subject), StoreID: store,
	})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var value struct {
			PendingCount *int64 `json:"pendingCount"`
		}
		return json.Unmarshal(raw, &value) == nil && value.PendingCount != nil && *value.PendingCount >= 0
	})
}

func validReservationNotification(n httpapi.ReservationNotification) bool {
	return httpapi.ValidSafeID(n.Id) && httpapi.ValidSafeID(n.ReservationId) &&
		httpapi.ValidSafeID(n.StoreId) && httpapi.ValidSafeID(n.OfferId) &&
		n.OfferTitle != "" && n.StoreName != "" && !n.CreatedAt.IsZero() && n.Kind.Valid()
}

func (a *Notifications) listReservationEvents(w http.ResponseWriter, r *http.Request, store *int64, before *int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if len(r.URL.Query()["before"]) > 1 || (store != nil && !httpapi.ValidSafeID(*store)) || (before != nil && !httpapi.ValidSafeID(*before)) {
		httpapi.WriteError(w, 400)
		return
	}
	opt := func(n *int64) pgtype.Int8 {
		if n == nil {
			return pgtype.Int8{}
		}
		return pgtype.Int8{Int64: *n, Valid: true}
	}
	raw, err := a.queries.ListReservationEventNotifications(r.Context(), queries.ListReservationEventNotificationsParams{
		Subject: basketSubject(subject), StoreID: opt(store), BeforeID: opt(before),
	})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var page httpapi.ReservationNotificationPage
		if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 20 || (page.More && len(page.Items) != 20) {
			return false
		}
		for i, n := range page.Items {
			if !validReservationNotification(n) ||
				(store != nil && n.StoreId != *store) ||
				(before != nil && n.Id >= *before) ||
				(i > 0 && page.Items[i-1].Id <= n.Id) {
				return false
			}
		}
		return true
	})
}

func (a *Notifications) readReservationEvent(w http.ResponseWriter, r *http.Request, store *int64, id int64) {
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
	raw, err := a.queries.ReadReservationEventNotification(r.Context(), queries.ReadReservationEventNotificationParams{
		Subject: basketSubject(subject), StoreID: storeID, Target: id,
	})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var n httpapi.ReservationNotification
		return json.Unmarshal(raw, &n) == nil && validReservationNotification(n) && n.Id == id && n.Read &&
			(store == nil || n.StoreId == *store)
	})
}

func (a *Notifications) ListCustomerReservationNotifications(w http.ResponseWriter, r *http.Request, p httpapi.ListCustomerReservationNotificationsParams) {
	a.listReservationEvents(w, r, nil, p.Before)
}

func (a *Notifications) ReadCustomerReservationNotification(w http.ResponseWriter, r *http.Request, id int64) {
	a.readReservationEvent(w, r, nil, id)
}

func (a *Notifications) ListMerchantReservationNotifications(w http.ResponseWriter, r *http.Request, store int64, p httpapi.ListMerchantReservationNotificationsParams) {
	a.listReservationEvents(w, r, &store, p.Before)
}

func (a *Notifications) ReadMerchantReservationNotification(w http.ResponseWriter, r *http.Request, store, id int64) {
	a.readReservationEvent(w, r, &store, id)
}
