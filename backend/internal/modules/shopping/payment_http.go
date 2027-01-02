package shopping

import (
	"encoding/json"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (h *Handler) HandlePayBalance(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := h.requireCustomer(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if h.writer == nil || !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 2048, "revision", "amountMinor")
	revision, rok := httpapi.ParseStrictInt64(fields["revision"], 1, maxSafeRevision)
	amount, aok := httpapi.ParseStrictInt64(fields["amountMinor"], 1, maxSafeRevision)
	if !ok || !rok || !aok {
		httpapi.WriteError(w, 400)
		return
	}
	next, err := h.writer.PayBalance(r.Context(), subject, id, revision, amount)
	if err != nil {
		writeFailure(w, err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(RequestResult{ID: id, State: StateReceivedHub, Revision: next})
}
