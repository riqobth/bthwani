package support

import (
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validNote(n httpapi.SupportNote) bool {
	return httpapi.ValidSafeID(n.Id) && !n.CreatedAt.IsZero() && httpapi.ValidTextField(n.Body, 1000)
}

func (s Support) ListOperatorSupportNotes(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListOperatorSupportNotesParams) {
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	cut, ok := cursor(r, p.Before)
	if !ok || !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ReadNotes(r.Context(), queries.ReadNotesParams{Subject: subject, Target: id, BeforeID: cut})
	respond(w, raw, err, func(page httpapi.SupportNotePage) bool {
		if page.Items == nil || len(page.Items) > 50 || (page.More && len(page.Items) != 50) {
			return false
		}
		for i, n := range page.Items {
			if !validNote(n) || (p.Before != nil && n.Id >= *p.Before) || (i > 0 && page.Items[i-1].Id <= n.Id) {
				return false
			}
		}
		return true
	})
}

func (s Support) AddOperatorSupportNote(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStringFields(r.Body, 8192, "requestId", "body")
	key, keyOK := requestKey(f["requestId"])
	if !ok || !keyOK || !httpapi.ValidTextField(f["body"], 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.AddNote(r.Context(), queries.AddNoteParams{Subject: subject, Target: id, RequestKey: key, Message: f["body"]})
	respond(w, raw, err, func(n httpapi.SupportNote) bool {
		return validNote(n) && n.Body == f["body"]
	})
}
