package support

import (
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validSafetyEscalation(e httpapi.OrderSafetyEscalation) bool {
	if !httpapi.ValidSafeID(e.Id) || !httpapi.ValidSafeID(e.OrderId) || !httpapi.ValidSafeID(e.Version) ||
		e.Reason == "" || !httpapi.ValidTextField(e.Reason, 1000) || e.CreatedAt.IsZero() {
		return false
	}
	switch string(e.State) {
	case "open":
		return e.ResolvedAt == nil && e.ResolvedBy == nil && e.Resolution == nil
	case "resolved":
		return e.ResolvedAt != nil && !e.ResolvedAt.Before(e.CreatedAt) && e.ResolvedBy != nil && httpapi.ValidSafeID(*e.ResolvedBy) && e.Resolution != nil && httpapi.ValidTextField(*e.Resolution, 1000)
	}
	return false
}

func (s Support) ListOperatorOrderSafety(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorOrderSafetyParams) {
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
	raw, err := s.queries.ListOrderSafety(r.Context(), queries.ListOrderSafetyParams{Subject: subject, BeforeID: before, FilterState: state})
	respond(w, raw, err, func(page httpapi.OrderSafetyQueue) bool {
		if page.Items == nil || len(page.Items) > 20 || (page.More && len(page.Items) != 20) {
			return false
		}
		for i, e := range page.Items {
			if !validSafetyEscalation(e) || (p.Before != nil && e.Id >= *p.Before) || (i > 0 && page.Items[i-1].Id <= e.Id) || (state != "all" && string(e.State) != state) {
				return false
			}
		}
		return true
	})
}

func (s Support) ResolveOperatorOrderSafety(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	f, valid := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "reason")
	key, _ := f["requestId"].(string)
	request, keyOK := httpapi.ParseCanonicalUUID(key)
	reason, _ := f["reason"].(string)
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) || !valid || !keyOK || reason == "" || !httpapi.ValidTextField(reason, 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ResolveOrderSafety(r.Context(), queries.ResolveOrderSafetyParams{Subject: subject, Target: id, RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Reason: reason})
	respond(w, raw, err, func(e httpapi.OrderSafetyEscalation) bool {
		return validSafetyEscalation(e) && e.Id == id && string(e.State) == "resolved" && e.Resolution != nil && *e.Resolution == reason
	})
}

func (s Support) ReadOperatorOrderSafety(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ReadOrderSafety(r.Context(), queries.ReadOrderSafetyParams{Subject: subject, Target: id})
	respond(w, raw, err, func(e httpapi.OrderSafetyEscalation) bool { return validSafetyEscalation(e) && e.Id == id })
}
