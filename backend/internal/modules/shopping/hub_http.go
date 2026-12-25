package shopping

import (
	"encoding/json"
	"net/http"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (h *Handler) HandleHubRequests(w http.ResponseWriter, r *http.Request) {
	if h.requireOperator == nil {
		http.Error(w, "unavailable", 503)
		return
	}
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	var before *int64
	for key, values := range r.URL.Query() {
		if key != "before" || len(values) != 1 {
			http.Error(w, "invalid cursor", 400)
			return
		}
		n, err := strconv.ParseInt(values[0], 10, 64)
		if err != nil || !httpapi.ValidSafeID(n) || strconv.FormatInt(n, 10) != values[0] {
			http.Error(w, "invalid cursor", 400)
			return
		}
		before = &n
	}
	rows, err := h.reader.ListHubRequests(r.Context(), subject, before)
	if err != nil {
		writeFailure(w, err)
		return
	}
	if rows == nil {
		rows = []HubRequest{}
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(map[string]any{"items": rows})
}

func (h *Handler) HandleHubReceipt(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := h.purchaseOperator(w, r, id)
	if !ok {
		return
	}
	if h.writer == nil {
		http.Error(w, "unavailable", 503)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 4096, []string{"revision", "conditionNote"}, nil)
	revision, revOK := httpapi.ParseStrictInt64(fields["revision"], 1, maxSafeRevision-1)
	note, noteOK := fields["conditionNote"].(string)
	note = strings.TrimSpace(note)
	if !ok || !revOK || !noteOK || note == "" || utf8.RuneCountInString(note) > 500 || strings.IndexFunc(note, unicode.IsControl) >= 0 {
		http.Error(w, "invalid receipt", 400)
		return
	}
	next, err := h.writer.RecordHubReceipt(r.Context(), subject, id, revision, note)
	if err != nil {
		writeFailure(w, err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(RequestResult{ID: id, State: StateReceivedHub, Revision: next})
}
