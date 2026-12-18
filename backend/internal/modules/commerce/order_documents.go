package commerce

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// PDF bytes remain untrusted and are never executed or rendered by the server.
func validOrderDocument(content []byte) bool {
	return len(content) >= 12 && len(content) <= 1048576 && bytes.HasPrefix(content, []byte("%PDF-")) &&
		bytes.Contains(content[max(0, len(content)-1024):], []byte("%%EOF"))
}

func (a Commerce) readDocument(w http.ResponseWriter, r *http.Request, order int64, store pgtype.Int8, message int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(order) || !httpapi.ValidSafeID(message) || (store.Valid && !httpapi.ValidSafeID(store.Int64)) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadOrderDocument(r.Context(), commercequeries.ReadOrderDocumentParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: order, TargetStore: store, TargetMessage: message})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	var doc httpapi.OrderDocument
	if json.Unmarshal(raw, &doc) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	content, err := base64.StdEncoding.Strict().DecodeString(doc.Base64)
	if err != nil || !validOrderDocument(content) {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Cache-Control", "private, no-store")
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func (a Commerce) GetCustomerOrderDocument(w http.ResponseWriter, r *http.Request, id, messageId int64) {
	a.readDocument(w, r, id, pgtype.Int8{}, messageId)
}
func (a Commerce) GetStoreOrderDocument(w http.ResponseWriter, r *http.Request, id, orderId, messageId int64) {
	a.readDocument(w, r, orderId, pgtype.Int8{Int64: id, Valid: true}, messageId)
}
