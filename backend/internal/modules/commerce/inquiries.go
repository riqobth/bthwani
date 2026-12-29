package commerce

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func inquiryResult(w http.ResponseWriter, raw []byte, err error, kind string) {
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
	validMessage := func(m httpapi.InquiryMessage) bool {
		return httpapi.ValidSafeID(m.Id) && m.Role.Valid() && validMessageBody(m.Body) && !m.SentAt.IsZero() &&
			((m.ItemId == nil && m.ItemTitle == nil) || (m.ItemId != nil && m.ItemTitle != nil && httpapi.ValidSafeID(*m.ItemId) && httpapi.ValidTextField(*m.ItemTitle, 200)))
	}
	valid := false
	switch kind {
	case "message":
		var m httpapi.InquiryMessage
		valid = json.Unmarshal(raw, &m) == nil && validMessage(m)
	case "page":
		var p httpapi.InquiryPage
		if json.Unmarshal(raw, &p) == nil && p.Items != nil && len(p.Items) <= 50 && (!p.More || len(p.Items) == 50) &&
			(p.InquiryId == nil || httpapi.ValidSafeID(*p.InquiryId)) && (p.InquiryId != nil || len(p.Items) == 0) {
			valid = true
			for i, m := range p.Items {
				if !validMessage(m) || (i > 0 && p.Items[i-1].Id <= m.Id) {
					valid = false
					break
				}
			}
		}
	case "inbox":
		var p httpapi.InquiryInbox
		if json.Unmarshal(raw, &p) == nil && p.Items != nil && len(p.Items) <= 50 && (!p.More || len(p.Items) == 50) {
			valid = true
			for i, m := range p.Items {
				if !httpapi.ValidSafeID(m.Id) || !httpapi.ValidSafeID(m.LatestId) || !validMessageBody(m.Body) || m.SentAt.IsZero() || (i > 0 && p.Items[i-1].Id <= m.Id) {
					valid = false
					break
				}
			}
		}
	}
	if !valid {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Cache-Control", "private, no-store")
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func inquiryScope(store, thread int64, merchant bool) bool {
	return httpapi.ValidSafeID(store) && (!merchant || httpapi.ValidSafeID(thread))
}
func inquiryNumber(n *int64) pgtype.Int8 {
	if n == nil {
		return pgtype.Int8{}
	}
	return pgtype.Int8{Int64: *n, Valid: true}
}
func inquiryThread(thread int64, merchant bool) pgtype.Int8 {
	if !merchant {
		return pgtype.Int8{}
	}
	return pgtype.Int8{Int64: thread, Valid: true}
}
func (a Commerce) inquiryPage(w http.ResponseWriter, r *http.Request, store, thread int64, merchant bool, before *int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !inquiryScope(store, thread, merchant) || len(r.URL.Query()["before"]) > 1 || (before != nil && !httpapi.ValidSafeID(*before)) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.InquiryPage(r.Context(), queries.InquiryPageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetInquiry: inquiryThread(thread, merchant),
		Merchant: merchant, BeforeID: inquiryNumber(before)})
	inquiryResult(w, raw, err, "page")
}
func (a Commerce) sendInquiry(w http.ResponseWriter, r *http.Request, store, thread int64, merchant bool) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !inquiryScope(store, thread, merchant) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 8192, []string{"requestId", "body"}, []string{"itemId"})
	key, keyOK := fields["requestId"].(string)
	body, bodyOK := fields["body"].(string)
	request, valid := httpapi.ParseCanonicalUUID(key)
	var item pgtype.Int8
	if value, exists := fields["itemId"]; exists {
		n, valid := httpapi.ParseStrictInt64(value, 1, 9007199254740991)
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		item = pgtype.Int8{Int64: n, Valid: true}
	}
	if !ok || !keyOK || !bodyOK || !valid || !validMessageBody(body) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SendInquiry(r.Context(), queries.SendInquiryParams{Subject: pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore: store, TargetInquiry: inquiryThread(thread, merchant), Merchant: merchant, RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Message: body, Item: item})
	inquiryResult(w, raw, err, "message")
}
func (a Commerce) markInquiry(w http.ResponseWriter, r *http.Request, store, thread int64, merchant bool) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !inquiryScope(store, thread, merchant) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 1024, "throughId")
	through, valid := httpapi.ParseStrictInt64(fields["throughId"], 1, 9007199254740991)
	if !ok || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	result, err := a.queries.MarkInquiryRead(r.Context(), queries.MarkInquiryReadParams{Subject: pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore: store, TargetInquiry: inquiryThread(thread, merchant), Merchant: merchant, ThroughMessage: through})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if result != 200 {
		httpapi.WriteError(w, 404)
		return
	}
	httpapi.WriteJSON(w, 200, httpapi.InquiryReadInput{ThroughId: through})
}
func (a Commerce) ReadMyStoreInquiry(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ReadMyStoreInquiryParams) {
	a.inquiryPage(w, r, id, 0, false, p.Before)
}
func (a Commerce) SendMyStoreInquiry(w http.ResponseWriter, r *http.Request, id int64) {
	a.sendInquiry(w, r, id, 0, false)
}
func (a Commerce) MarkMyStoreInquiryRead(w http.ResponseWriter, r *http.Request, id int64) {
	a.markInquiry(w, r, id, 0, false)
}
func (a Commerce) ReadStoreInquiry(w http.ResponseWriter, r *http.Request, id, thread int64, p httpapi.ReadStoreInquiryParams) {
	a.inquiryPage(w, r, id, thread, true, p.Before)
}
func (a Commerce) SendStoreInquiry(w http.ResponseWriter, r *http.Request, id, thread int64) {
	a.sendInquiry(w, r, id, thread, true)
}
func (a Commerce) MarkStoreInquiryRead(w http.ResponseWriter, r *http.Request, id, thread int64) {
	a.markInquiry(w, r, id, thread, true)
}
func (a Commerce) ListStoreInquiries(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListStoreInquiriesParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()["before"]) > 1 || (p.Before != nil && !httpapi.ValidSafeID(*p.Before)) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.InquiryInbox(r.Context(), queries.InquiryInboxParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, BeforeID: inquiryNumber(p.Before)})
	inquiryResult(w, raw, err, "inbox")
}
