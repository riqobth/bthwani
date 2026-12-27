package support

import (
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validEscalation(e httpapi.SupportEscalation) bool {
	return httpapi.ValidSafeID(e.CaseId) && httpapi.ValidSafeID(e.ActorId) &&
		!e.CreatedAt.IsZero() && httpapi.ValidTextField(e.Reason, 1000)
}

func (s Support) ReadOperatorSupportEscalation(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ReadEscalation(r.Context(), queries.ReadEscalationParams{Subject: subject, Target: id})
	respond(w, raw, err, func(e httpapi.SupportEscalation) bool {
		return validEscalation(e) && e.CaseId == id
	})
}

func (s Support) EscalateOperatorSupportCase(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStringFields(r.Body, 8192, "requestId", "reason")
	key, keyOK := requestKey(f["requestId"])
	if !ok || !keyOK || !httpapi.ValidTextField(f["reason"], 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.Escalate(r.Context(), queries.EscalateParams{Subject: subject, Target: id, RequestKey: key, Reason: f["reason"]})
	respond(w, raw, err, func(e httpapi.SupportEscalation) bool {
		return validEscalation(e) && e.CaseId == id && e.Reason == f["reason"]
	})
}
