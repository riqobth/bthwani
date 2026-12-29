package support

import (
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validOrderAttentionEscalation(e httpapi.OrderAttentionEscalation) bool {
	if !httpapi.ValidSafeID(e.Id) || !httpapi.ValidSafeID(e.OrderId) || !httpapi.ValidSafeID(e.StoreId) ||
		!httpapi.ValidSafeID(e.PolicyVersion) || e.DueAt.IsZero() || e.CreatedAt.IsZero() ||
		(string(e.Kind) != "accept_escalation" && string(e.Kind) != "pickup_escalation") {
		return false
	}
	switch string(e.State) {
	case "open":
		return e.ResolvedAt == nil && e.ResolvedBy == nil && e.Reason == nil
	case "resolved":
		return !e.Active && e.ResolvedAt != nil && !e.ResolvedAt.IsZero() && e.ResolvedBy != nil &&
			httpapi.ValidSafeID(*e.ResolvedBy) && e.Reason != nil && httpapi.ValidTextField(*e.Reason, 1000)
	}
	return false
}

func (s Support) ListOperatorOrderAttention(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorOrderAttentionParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	before, ok := cursor(r, p.Before)
	state := "open"
	if p.State != nil {
		state = string(*p.State)
	}
	if !ok || len(r.URL.Query()["state"]) > 1 || (state != "open" && state != "resolved" && state != "all") {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ListOrderAttentionEscalations(r.Context(), queries.ListOrderAttentionEscalationsParams{
		Subject: subject, BeforeID: before, FilterState: state})
	respond(w, raw, err, func(page httpapi.OrderAttentionEscalationPage) bool {
		if page.Items == nil || len(page.Items) > 20 || (page.More && len(page.Items) != 20) {
			return false
		}
		for i, e := range page.Items {
			if !validOrderAttentionEscalation(e) || (p.Before != nil && e.Id >= *p.Before) || (i > 0 && page.Items[i-1].Id <= e.Id) ||
				(state == "open" && (string(e.State) != "open" || !e.Active)) || (state == "resolved" && string(e.State) != "resolved") {
				return false
			}
		}
		return true
	})
}
func (s Support) ReadOperatorOrderAttention(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ReadOrderAttentionEscalation(r.Context(), queries.ReadOrderAttentionEscalationParams{Subject: subject, Target: id})
	respond(w, raw, err, func(e httpapi.OrderAttentionEscalation) bool { return validOrderAttentionEscalation(e) && e.Id == id })
}
func (s Support) ResolveOperatorOrderAttention(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "reason")
	key, keyOK := fields["requestId"].(string)
	reason, reasonOK := fields["reason"].(string)
	request, requestOK := httpapi.ParseCanonicalUUID(key)
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) || !valid || !keyOK || !requestOK || !reasonOK ||
		!httpapi.ValidTextField(reason, 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ResolveOrderAttentionEscalation(r.Context(), queries.ResolveOrderAttentionEscalationParams{
		Subject: subject, Target: id, RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Reason: reason})
	respond(w, raw, err, func(e httpapi.OrderAttentionEscalation) bool {
		return validOrderAttentionEscalation(e) && e.Id == id && string(e.State) == "resolved" && e.Reason != nil && *e.Reason == reason
	})
}
