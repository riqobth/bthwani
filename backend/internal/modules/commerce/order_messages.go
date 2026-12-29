package commerce

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"strings"
	"unicode"
	"unicode/utf8"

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
		return httpapi.ValidSafeID(m.Id) && m.Role.Valid() && (m.Audio == nil || bool(*m.Audio)) &&
			(m.Document == nil || bool(*m.Document)) && (m.Image == nil || bool(*m.Image)) && (m.Video == nil || bool(*m.Video)) &&
			inquiryMediaCount(m.Audio != nil, m.Document != nil, m.Image != nil, m.Video != nil) <= 1 && validMessageBody(m.Body) && !m.SentAt.IsZero()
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
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 1400000,
		[]string{"requestId", "body"}, []string{"audioType", "audioBase64", "documentBase64", "visualType", "visualBase64"})
	requestID, idOK := fields["requestId"].(string)
	body, bodyOK := fields["body"].(string)
	key, validKey := httpapi.ParseCanonicalUUID(requestID)
	if !ok || !idOK || !bodyOK || !validKey || !validMessageBody(body) {
		httpapi.WriteError(w, 400)
		return
	}
	if a.sendOrderVisual(w, r, subject, order, store, key, body, fields) {
		return
	}
	media, hasMedia := fields["audioType"]
	encoded, hasAudio := fields["audioBase64"]
	if document, hasDocument := fields["documentBase64"]; hasDocument {
		value, valueOK := document.(string)
		content, decodeErr := base64.StdEncoding.Strict().DecodeString(value)
		if hasMedia || hasAudio || !valueOK || body != "مستند PDF" || decodeErr != nil ||
			!validOrderDocument(content) || base64.StdEncoding.EncodeToString(content) != value {
			httpapi.WriteError(w, 400)
			return
		}
		raw, err := a.queries.SendOrderDocument(r.Context(), commercequeries.SendOrderDocumentParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: order, TargetStore: store,
			RequestKey: pgtype.UUID{Bytes: key, Valid: true}, Content: content})
		writeMessageResult(w, raw, err, false)
		return
	}
	if hasMedia || hasAudio {
		mediaType, mediaOK := media.(string)
		audio, audioOK := encoded.(string)
		content, decodeErr := base64.StdEncoding.Strict().DecodeString(audio)
		if !hasMedia || !hasAudio || !mediaOK || !audioOK || body != "رسالة صوتية" ||
			decodeErr != nil || !validOrderAudio(mediaType, content) || base64.StdEncoding.EncodeToString(content) != audio {
			httpapi.WriteError(w, 400)
			return
		}
		raw, err := a.queries.SendOrderAudio(r.Context(), commercequeries.SendOrderAudioParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: order, TargetStore: store,
			RequestKey: pgtype.UUID{Bytes: key, Valid: true}, Media: mediaType, Content: content})
		writeMessageResult(w, raw, err, false)
		return
	}

	raw, err := a.queries.SendOrderMessage(r.Context(), commercequeries.SendOrderMessageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: order, TargetStore: store,
		RequestKey: pgtype.UUID{Bytes: key, Valid: true}, Message: body})
	if err == nil {
		var message httpapi.OrderMessage
		if json.Unmarshal(raw, &message) == nil && (message.Audio != nil || message.Document != nil) {
			httpapi.WriteError(w, 409)
			return
		}
	}
	writeMessageResult(w, raw, err, false)
}

func validOrderAudio(media string, content []byte) bool {
	if len(content) < 12 || len(content) > 1048576 {
		return false
	}
	switch media {
	case "audio/mp4":
		return bytes.Equal(content[4:8], []byte("ftyp"))
	case "audio/webm":
		return bytes.HasPrefix(content, []byte{0x1a, 0x45, 0xdf, 0xa3})
	case "audio/ogg":
		return bytes.HasPrefix(content, []byte("OggS")) && bytes.Contains(content[:min(len(content), 128)], []byte("OpusHead"))
	default:
		return false
	}
}

func (a Commerce) readAudio(w http.ResponseWriter, r *http.Request, order int64, store pgtype.Int8, message int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(order) || !httpapi.ValidSafeID(message) || (store.Valid && !httpapi.ValidSafeID(store.Int64)) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadOrderAudio(r.Context(), commercequeries.ReadOrderAudioParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: order, TargetStore: store, TargetMessage: message})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	var audio httpapi.OrderAudio
	if json.Unmarshal(raw, &audio) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	content, err := base64.StdEncoding.Strict().DecodeString(audio.Base64)
	if err != nil || !validOrderAudio(string(audio.MediaType), content) {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Cache-Control", "private, no-store")
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func (a Commerce) GetCustomerOrderAudio(w http.ResponseWriter, r *http.Request, id, messageId int64) {
	a.readAudio(w, r, id, pgtype.Int8{}, messageId)
}
func (a Commerce) GetStoreOrderAudio(w http.ResponseWriter, r *http.Request, id, orderId, messageId int64) {
	a.readAudio(w, r, orderId, pgtype.Int8{Int64: id, Valid: true}, messageId)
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
