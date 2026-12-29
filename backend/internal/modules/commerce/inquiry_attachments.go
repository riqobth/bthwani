package commerce

import (
	"encoding/base64"
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// sendInquiryAttachment handles the optional media fields of an inquiry message.
func (a Commerce) sendInquiryAttachment(w http.ResponseWriter, r *http.Request, subject [16]byte, store, thread int64, merchant bool, request [16]byte, body string, item pgtype.Int8, fields map[string]any) bool {
	media, hasMedia := fields["audioType"]
	audio, hasAudio := fields["audioBase64"]
	document, hasDocument := fields["documentBase64"]
	if !hasMedia && !hasAudio && !hasDocument {
		return false
	}
	var mediaType, encoded string
	if hasDocument {
		var ok bool
		encoded, ok = document.(string)
		if !ok || hasMedia || hasAudio || body != "مستند PDF" {
			httpapi.WriteError(w, 400)
			return true
		}
		mediaType = "application/pdf"
	} else {
		var mediaOK, audioOK bool
		mediaType, mediaOK = media.(string)
		encoded, audioOK = audio.(string)
		if !hasMedia || !hasAudio || !mediaOK || !audioOK || body != "رسالة صوتية" {
			httpapi.WriteError(w, 400)
			return true
		}
	}
	content, err := base64.StdEncoding.Strict().DecodeString(encoded)
	valid := validOrderAudio(mediaType, content)
	if mediaType == "application/pdf" {
		valid = validOrderDocument(content)
	}
	if err != nil || !valid || base64.StdEncoding.EncodeToString(content) != encoded {
		httpapi.WriteError(w, 400)
		return true
	}
	raw, err := a.queries.SendInquiryAttachment(r.Context(), queries.SendInquiryAttachmentParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetInquiry: inquiryThread(thread, merchant),
		Merchant: merchant, RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Media: mediaType, Content: content, Item: item,
	})
	inquiryResult(w, raw, err, "message")
	return true
}

func (a Commerce) readInquiryAttachment(w http.ResponseWriter, r *http.Request, store, thread, message int64, merchant bool, media httpapi.InquiryAttachmentKind) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !inquiryScope(store, thread, merchant) || !httpapi.ValidSafeID(message) || !media.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	if media == httpapi.InquiryAttachmentKindImage || media == httpapi.InquiryAttachmentKindVideo {
		raw, err := a.queries.ReadInquiryVisual(r.Context(), queries.ReadInquiryVisualParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetInquiry: inquiryThread(thread, merchant),
			Merchant: merchant, TargetMessage: message, Kind: string(media),
		})
		writeConversationVisual(w, raw, err, string(media))
		return
	}
	raw, err := a.queries.ReadInquiryAttachment(r.Context(), queries.ReadInquiryAttachmentParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetInquiry: inquiryThread(thread, merchant),
		Merchant: merchant, TargetMessage: message, Media: string(media),
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	var attachment httpapi.InquiryAttachment
	if json.Unmarshal(raw, &attachment) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	content, err := base64.StdEncoding.Strict().DecodeString(attachment.Base64)
	valid := media == httpapi.InquiryAttachmentKindAudio && validOrderAudio(string(attachment.MediaType), content)
	if media == httpapi.InquiryAttachmentKindDocument {
		valid = string(attachment.MediaType) == "application/pdf" && validOrderDocument(content)
	}
	if err != nil || !valid {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Cache-Control", "private, no-store")
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func (a Commerce) GetMyStoreInquiryAttachment(w http.ResponseWriter, r *http.Request, id, messageId int64, media httpapi.InquiryAttachmentKind) {
	a.readInquiryAttachment(w, r, id, 0, messageId, false, media)
}
func (a Commerce) GetStoreInquiryAttachment(w http.ResponseWriter, r *http.Request, id, inquiryId, messageId int64, media httpapi.InquiryAttachmentKind) {
	a.readInquiryAttachment(w, r, id, inquiryId, messageId, true, media)
}
