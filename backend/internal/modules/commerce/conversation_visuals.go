package commerce

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"image"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/platform/mediaimage"
	"github.com/riqobth/bthwani/backend/internal/platform/mediavideo"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const conversationVisualLimit = 1048576

// Images are decoded and re-encoded before storage. Video is decoded and
// re-encoded by the bounded local processor. Retries use canonical output.
func prepareConversationVisual(ctx context.Context, media, encoded string) (string, []byte, error) {
	content, err := base64.StdEncoding.Strict().DecodeString(encoded)
	if err != nil || len(content) < 12 || len(content) > conversationVisualLimit || base64.StdEncoding.EncodeToString(content) != encoded {
		return "", nil, mediavideo.ErrInvalid
	}
	if media == "video/mp4" {
		clean, err := mediavideo.Sanitize(ctx, content, conversationVisualLimit)
		if err != nil {
			return "", nil, err
		}
		return media, clean, nil
	}
	if media != "image/jpeg" && media != "image/png" {
		return "", nil, mediavideo.ErrInvalid
	}
	_, format, err := image.DecodeConfig(bytes.NewReader(content))
	if err != nil || (media == "image/jpeg" && format != "jpeg") || (media == "image/png" && format != "png") {
		return "", nil, mediavideo.ErrInvalid
	}
	clean, ok := mediaimage.Sanitize(content)
	if !ok || len(clean) > conversationVisualLimit {
		return "", nil, mediavideo.ErrInvalid
	}
	return "image/jpeg", clean, nil
}

func conversationVisualFields(ctx context.Context, fields map[string]any, body string) (media string, content []byte, found bool, err error) {
	m, hasMedia := fields["visualType"]
	b, hasBytes := fields["visualBase64"]
	if !hasMedia && !hasBytes {
		return "", nil, false, nil
	}
	for _, key := range []string{"audioType", "audioBase64", "documentBase64"} {
		if _, ok := fields[key]; ok {
			return "", nil, true, mediavideo.ErrInvalid
		}
	}
	media, mediaOK := m.(string)
	encoded, bytesOK := b.(string)
	if !hasMedia || !hasBytes || !mediaOK || !bytesOK ||
		(media == "video/mp4" && body != "فيديو مسجل") || (media != "video/mp4" && body != "صورة") {
		return "", nil, true, mediavideo.ErrInvalid
	}
	media, content, err = prepareConversationVisual(ctx, media, encoded)
	return media, content, true, err
}

func visualAccess(w http.ResponseWriter, raw []byte, err error) bool {
	if err != nil {
		httpapi.WriteError(w, 503)
		return false
	}
	if string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return false
	}
	if !json.Valid(raw) || len(raw) == 0 || raw[0] != '{' {
		httpapi.WriteError(w, 503)
		return false
	}
	return true
}

func visualError(w http.ResponseWriter, err error) {
	if errors.Is(err, mediavideo.ErrUnavailable) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteError(w, 400)
}

// Compare the original upload on retry even when encoder output differs
// across hosts. Only the digest and sanitized media are persisted.
func visualInputDigest(fields map[string]any) []byte {
	encoded, _ := fields["visualBase64"].(string)
	original, _ := base64.StdEncoding.DecodeString(encoded)
	digest := sha256.Sum256(original)
	return digest[:]
}

func (a Commerce) sendOrderVisual(w http.ResponseWriter, r *http.Request, subject [16]byte, order int64, store pgtype.Int8, key [16]byte, body string, fields map[string]any) bool {
	if _, ok := fields["visualType"]; !ok {
		if _, ok = fields["visualBase64"]; !ok {
			return false
		}
	}
	// Authorize the resource before allocating decoding or transcoding resources.
	access, err := a.queries.ReadOrderMessages(r.Context(), queries.ReadOrderMessagesParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: order, TargetStore: store,
	})
	if !visualAccess(w, access, err) {
		return true
	}
	media, content, _, err := conversationVisualFields(r.Context(), fields, body)
	if err != nil {
		visualError(w, err)
		return true
	}
	raw, err := a.queries.SendOrderVisual(r.Context(), queries.SendOrderVisualParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: order, TargetStore: store,
		RequestKey: pgtype.UUID{Bytes: key, Valid: true}, Media: media, Content: content, InputDigest: visualInputDigest(fields),
	})
	writeMessageResult(w, raw, err, false)
	return true
}

func (a Commerce) sendInquiryVisual(w http.ResponseWriter, r *http.Request, subject [16]byte, store, thread int64, merchant bool, key [16]byte, body string, item pgtype.Int8, fields map[string]any) bool {
	if _, ok := fields["visualType"]; !ok {
		if _, ok = fields["visualBase64"]; !ok {
			return false
		}
	}
	access, err := a.queries.InquiryPage(r.Context(), queries.InquiryPageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetInquiry: inquiryThread(thread, merchant), Merchant: merchant,
	})
	if !visualAccess(w, access, err) {
		return true
	}
	media, content, _, err := conversationVisualFields(r.Context(), fields, body)
	if err != nil {
		visualError(w, err)
		return true
	}
	raw, err := a.queries.SendInquiryVisual(r.Context(), queries.SendInquiryVisualParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetInquiry: inquiryThread(thread, merchant),
		Merchant: merchant, RequestKey: pgtype.UUID{Bytes: key, Valid: true}, Media: media, Content: content, InputDigest: visualInputDigest(fields), Item: item,
	})
	inquiryResult(w, raw, err, "message")
	return true
}

func writeConversationVisual(w http.ResponseWriter, raw []byte, err error, kind string) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	var visual httpapi.ConversationVisual
	if json.Unmarshal(raw, &visual) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	content, err := base64.StdEncoding.Strict().DecodeString(visual.Base64)
	media := string(visual.MediaType)
	valid := false
	if kind == "video" && media == "video/mp4" {
		valid = mediavideo.ValidMP4(content, conversationVisualLimit)
	}
	if kind == "image" && (media == "image/jpeg" || media == "image/png") {
		_, format, decodeErr := image.DecodeConfig(bytes.NewReader(content))
		valid = decodeErr == nil && len(content) <= conversationVisualLimit && ((media == "image/jpeg" && format == "jpeg") || (media == "image/png" && format == "png"))
	}
	if err != nil || !valid {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Cache-Control", "private, no-store")
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func (a Commerce) readOrderVisual(w http.ResponseWriter, r *http.Request, order int64, store pgtype.Int8, message int64, kind httpapi.ConversationVisualKind) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(order) || !httpapi.ValidSafeID(message) || (store.Valid && !httpapi.ValidSafeID(store.Int64)) || !kind.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadOrderVisual(r.Context(), queries.ReadOrderVisualParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: order, TargetStore: store, TargetMessage: message, Kind: string(kind),
	})
	writeConversationVisual(w, raw, err, string(kind))
}
func (a Commerce) GetCustomerOrderVisual(w http.ResponseWriter, r *http.Request, id, messageId int64, kind httpapi.ConversationVisualKind) {
	a.readOrderVisual(w, r, id, pgtype.Int8{}, messageId, kind)
}
func (a Commerce) GetStoreOrderVisual(w http.ResponseWriter, r *http.Request, id, orderId, messageId int64, kind httpapi.ConversationVisualKind) {
	a.readOrderVisual(w, r, orderId, pgtype.Int8{Int64: id, Valid: true}, messageId, kind)
}

func inquiryMediaCount(flags ...bool) int {
	count := 0
	for _, flag := range flags {
		if flag {
			count++
		}
	}
	return count
}
