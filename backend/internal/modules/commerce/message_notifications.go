package commerce

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Commerce) unreadMessages(w http.ResponseWriter, r *http.Request, store pgtype.Int8, before *int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if (store.Valid && !httpapi.ValidSafeID(store.Int64)) || len(r.URL.Query()["before"]) > 1 || (before != nil && !httpapi.ValidSafeID(*before)) {
		httpapi.WriteError(w, 400)
		return
	}
	var cutoff pgtype.Int8
	if before != nil {
		cutoff = pgtype.Int8{Int64: *before, Valid: true}
	}
	raw, err := a.queries.UnreadOrderMessages(r.Context(), commercequeries.UnreadOrderMessagesParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, BeforeID: cutoff})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	var page httpapi.OrderMessageNotifications
	if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 20 || (page.More && len(page.Items) != 20) {
		httpapi.WriteError(w, 503)
		return
	}
	for i, item := range page.Items {
		if !httpapi.ValidSafeID(item.OrderId) || !httpapi.ValidSafeID(item.LatestId) || !httpapi.ValidSafeID(item.Count) ||
			(before != nil && item.LatestId >= *before) || (i > 0 && page.Items[i-1].LatestId <= item.LatestId) {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}
func (a Commerce) markMessages(w http.ResponseWriter, r *http.Request, order int64, store pgtype.Int8) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(order) || (store.Valid && !httpapi.ValidSafeID(store.Int64)) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 1024, "throughId")
	through, valid := httpapi.ParseStrictInt64(fields["throughId"], 1, 9007199254740991)
	if !ok || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	result, err := a.queries.MarkOrderMessagesRead(r.Context(), commercequeries.MarkOrderMessagesReadParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: order, TargetStore: store, ThroughMessage: through})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if result != 200 {
		httpapi.WriteError(w, 404)
		return
	}
	httpapi.WriteJSON(w, 200, httpapi.OrderMessageReadInput{ThroughId: through})
}
func (a Commerce) ListCustomerMessageNotifications(w http.ResponseWriter, r *http.Request, p httpapi.ListCustomerMessageNotificationsParams) {
	a.unreadMessages(w, r, pgtype.Int8{}, p.Before)
}
func (a Commerce) ListStoreMessageNotifications(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListStoreMessageNotificationsParams) {
	a.unreadMessages(w, r, pgtype.Int8{Int64: id, Valid: true}, p.Before)
}
func (a Commerce) MarkCustomerMessagesRead(w http.ResponseWriter, r *http.Request, id int64) {
	a.markMessages(w, r, id, pgtype.Int8{})
}
func (a Commerce) MarkStoreMessagesRead(w http.ResponseWriter, r *http.Request, id, orderId int64) {
	a.markMessages(w, r, orderId, pgtype.Int8{Int64: id, Valid: true})
}

func (a Commerce) messageHistory(w http.ResponseWriter, r *http.Request, store pgtype.Int8, before *int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if (store.Valid && !httpapi.ValidSafeID(store.Int64)) || len(r.URL.Query()["before"]) > 1 || (before != nil && !httpapi.ValidSafeID(*before)) {
		httpapi.WriteError(w, 400)
		return
	}
	var cutoff pgtype.Int8
	if before != nil {
		cutoff = pgtype.Int8{Int64: *before, Valid: true}
	}
	raw, err := a.queries.OrderMessageNotificationHistory(r.Context(), commercequeries.OrderMessageNotificationHistoryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, BeforeID: cutoff})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	var page httpapi.OrderMessageHistory
	if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 20 || (page.More && len(page.Items) != 20) {
		httpapi.WriteError(w, 503)
		return
	}
	for i, item := range page.Items {
		if !httpapi.ValidSafeID(item.Id) || !httpapi.ValidSafeID(item.OrderId) || item.SentAt.IsZero() ||
			(before != nil && item.Id >= *before) || (i > 0 && page.Items[i-1].Id <= item.Id) {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}
func (a Commerce) ListCustomerMessageHistory(w http.ResponseWriter, r *http.Request, p httpapi.ListCustomerMessageHistoryParams) {
	a.messageHistory(w, r, pgtype.Int8{}, p.Before)
}
func (a Commerce) ListStoreMessageHistory(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListStoreMessageHistoryParams) {
	a.messageHistory(w, r, pgtype.Int8{Int64: id, Valid: true}, p.Before)
}
