package commerce

import (
	"encoding/json"
	"net/http"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validMessageBody(body string) bool {
	if !utf8.ValidString(body) || body == "" || strings.TrimFunc(body, func(r rune) bool {
		return unicode.IsSpace(r) || r == '\ufeff'
	}) != body || utf8.RuneCountInString(body) > 1000 {
		return false
	}
	for _, r := range body {
		if unicode.IsControl(r) {
			return false
		}
	}
	return true
}

func writeMessageResult(w http.ResponseWriter, raw []byte, err error, page bool) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	validMessage := func(m httpapi.OrderMessage) bool {
		return httpapi.ValidSafeID(m.Id) && m.Role.Valid() && validMessageBody(m.Body) && !m.SentAt.IsZero()
	}
	if page {
		var p httpapi.OrderMessagePage
		if json.Unmarshal(raw, &p) != nil || p.Items == nil || len(p.Items) > 50 || (p.More && len(p.Items) != 50) {
			httpapi.WriteError(w, 503)
			return
		}
		for i, m := range p.Items {
			if !validMessage(m) || (i > 0 && p.Items[i-1].Id <= m.Id) {
				httpapi.WriteError(w, 503)
				return
			}
		}
	} else {
		var m httpapi.OrderMessage
		if json.Unmarshal(raw, &m) != nil || !validMessage(m) {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func (a Commerce) readMessages(w http.ResponseWriter, r *http.Request, order int64, store pgtype.Int8, before *int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(order) || (store.Valid && !httpapi.ValidSafeID(store.Int64)) ||
		len(r.URL.Query()["before"]) > 1 || (before != nil && !httpapi.ValidSafeID(*before)) {
		httpapi.WriteError(w, 400)
		return
	}
	var cutoff pgtype.Int8
	if before != nil {
		cutoff = pgtype.Int8{Int64: *before, Valid: true}
	}
	raw, err := a.queries.ReadOrderMessages(r.Context(), commercequeries.ReadOrderMessagesParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: order, TargetStore: store, BeforeID: cutoff})
	writeMessageResult(w, raw, err, true)
}

func (a Commerce) sendMessage(w http.ResponseWriter, r *http.Request, order int64, store pgtype.Int8) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(order) || (store.Valid && !httpapi.ValidSafeID(store.Int64)) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStringFields(r.Body, 8192, "requestId", "body")
	key, err := uuid.Parse(fields["requestId"])
	if !ok || err != nil || key == uuid.Nil || key.String() != fields["requestId"] || !validMessageBody(fields["body"]) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SendOrderMessage(r.Context(), commercequeries.SendOrderMessageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: order, TargetStore: store,
		RequestKey: pgtype.UUID{Bytes: key, Valid: true}, Message: fields["body"]})
	writeMessageResult(w, raw, err, false)
}
func (a Commerce) ListCustomerOrderMessages(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListCustomerOrderMessagesParams) {
	a.readMessages(w, r, id, pgtype.Int8{}, p.Before)
}
func (a Commerce) SendCustomerOrderMessage(w http.ResponseWriter, r *http.Request, id int64) {
	a.sendMessage(w, r, id, pgtype.Int8{})
}
func (a Commerce) ListStoreOrderMessages(w http.ResponseWriter, r *http.Request, id, orderId int64, p httpapi.ListStoreOrderMessagesParams) {
	a.readMessages(w, r, orderId, pgtype.Int8{Int64: id, Valid: true}, p.Before)
}
func (a Commerce) SendStoreOrderMessage(w http.ResponseWriter, r *http.Request, id, orderId int64) {
	a.sendMessage(w, r, orderId, pgtype.Int8{Int64: id, Valid: true})
}
