package shopping

import (
	"encoding/json"
	"errors"
	"net/http"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// groupQuery executes only the fixed, scoped RPCs selected by the HTTP adapter.
func (h *Handler) groupQuery(w http.ResponseWriter, r *http.Request, query string, args ...any) {
	var result []byte
	err := h.groups.db.QueryRow(r.Context(), query, args...).Scan(&result)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && (len(result) == 0 || string(result) == "null")) {
		http.Error(w, "not found", http.StatusNotFound)
		return
	}
	if err != nil {
		writeFailure(w, err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(json.RawMessage(result))
}

func (h *Handler) groupSubject(w http.ResponseWriter, r *http.Request, operator bool) (uuid.UUID, bool) {
	require := h.requireCustomer
	if operator {
		require = h.requireOperator
	}
	if require == nil || h.groups == nil {
		http.Error(w, "unavailable", 503)
		return uuid.Nil, false
	}
	subject, ok := require(w, r)
	w.Header().Set("Cache-Control", "no-store")
	return subject, ok
}

func groupCursor(w http.ResponseWriter, r *http.Request) (*int64, bool) {
	var before *int64
	for key, values := range r.URL.Query() {
		if key != "before" || len(values) != 1 {
			http.Error(w, "invalid cursor", 400)
			return nil, false
		}
		n, err := strconv.ParseInt(values[0], 10, 64)
		if err != nil || !httpapi.ValidSafeID(n) || strconv.FormatInt(n, 10) != values[0] {
			http.Error(w, "invalid cursor", 400)
			return nil, false
		}
		before = &n
	}
	return before, true
}

func groupFields(w http.ResponseWriter, r *http.Request, fields ...string) (map[string]any, bool) {
	data, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 16384, fields, nil)
	if !ok {
		http.Error(w, "invalid request", 400)
	}
	return data, ok
}
func groupCommand(data map[string]any) (uuid.UUID, bool) {
	raw, ok := data["commandId"].(string)
	if !ok {
		return uuid.Nil, false
	}
	key, err := uuid.Parse(raw)
	return key, err == nil && key != uuid.Nil && key.String() == raw
}
func groupRevision(v any) (int64, bool) { return httpapi.ParseStrictInt64(v, 1, maxSafeRevision-1) }
func groupNote(v any) (string, bool) {
	note, ok := v.(string)
	note = strings.TrimSpace(note)
	return note, ok && note != "" && utf8.RuneCountInString(note) <= 500 && strings.IndexFunc(note, unicode.IsControl) < 0
}
func validGroupIDs(w http.ResponseWriter, ids ...int64) bool {
	for _, id := range ids {
		if !httpapi.ValidSafeID(id) {
			http.Error(w, "invalid request", 400)
			return false
		}
	}
	return true
}
func badGroup(w http.ResponseWriter) { http.Error(w, "invalid request", 400) }

func (h *Handler) listGroups(w http.ResponseWriter, r *http.Request, audience string) {
	subject, ok := h.groupSubject(w, r, audience != "captain")
	if !ok {
		return
	}
	before, ok := groupCursor(w, r)
	if !ok {
		return
	}
	switch audience {
	case "candidates":
		h.groupQuery(w, r, `SELECT shopping.list_group_candidates($1,$2)`, subject, before)
	case "ready":
		h.groupQuery(w, r, `SELECT shopping.list_group_ready_requests($1,$2)`, subject, before)
	case "operator":
		h.groupQuery(w, r, `SELECT shopping.list_groups($1,'operator',$2)`, subject, before)
	case "captain":
		h.groupQuery(w, r, `SELECT shopping.list_groups($1,'captain',$2)`, subject, before)
	}
}

func (h *Handler) createGroup(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.groupSubject(w, r, true)
	if !ok {
		return
	}
	data, ok := groupFields(w, r, "commandId", "captainPersonId", "vehicleId", "selectionRevision", "identityRevision", "requests")
	if !ok {
		return
	}
	key, k := groupCommand(data)
	captain, c := groupRevision(data["captainPersonId"])
	vehicle, v := groupRevision(data["vehicleId"])
	selection, s := groupRevision(data["selectionRevision"])
	identity, i := groupRevision(data["identityRevision"])
	requests, a := data["requests"].([]any)
	if !k || !c || !v || !s || !i || !a || len(requests) < 1 || len(requests) > 20 {
		badGroup(w)
		return
	}
	last := int64(0)
	bindings := make([]map[string]int64, 0, len(requests))
	for _, raw := range requests {
		item, ok := raw.(map[string]any)
		if !ok || len(item) != 2 {
			badGroup(w)
			return
		}
		id, idOK := groupRevision(item["id"])
		revision, revOK := groupRevision(item["revision"])
		if !idOK || !revOK || id <= last {
			badGroup(w)
			return
		}
		last = id
		bindings = append(bindings, map[string]int64{"id": id, "revision": revision})
	}
	encoded, _ := json.Marshal(bindings)
	h.groupQuery(w, r, `SELECT shopping.create_group($1,$2,$3,$4,$5,$6,$7::jsonb)`, subject, key, captain, vehicle, selection, identity, string(encoded))
}

func (h *Handler) respondGroup(w http.ResponseWriter, r *http.Request, id int64, action string) {
	subject, ok := h.groupSubject(w, r, action == "cancel")
	if !ok || !validGroupIDs(w, id) {
		return
	}
	data, ok := groupFields(w, r, "commandId", "revision")
	if !ok {
		return
	}
	key, k := groupCommand(data)
	rev, v := groupRevision(data["revision"])
	if !k || !v {
		badGroup(w)
		return
	}
	h.groupQuery(w, r, `SELECT shopping.respond_group($1,$2,$3,$4,$5)`, subject, key, id, rev, action)
}

func (h *Handler) groupItemAction(w http.ResponseWriter, r *http.Request, id, request int64, action string) {
	operator := action == "cancel_item" || action == "release" || action == "receive_return"
	subject, ok := h.groupSubject(w, r, operator)
	if !ok || !validGroupIDs(w, id, request) {
		return
	}
	custody := action == "release" || action == "receive_return"
	fields := []string{"commandId", "groupRevision", "itemRevision"}
	if custody {
		fields = append(fields, "conditionNote")
	}
	data, ok := groupFields(w, r, fields...)
	if !ok {
		return
	}
	key, k := groupCommand(data)
	group, g := groupRevision(data["groupRevision"])
	item, i := groupRevision(data["itemRevision"])
	if !k || !g || !i {
		badGroup(w)
		return
	}
	if action == "cancel_item" {
		h.groupQuery(w, r, `SELECT shopping.cancel_group_item($1,$2,$3,$4,$5,$6)`, subject, key, id, request, group, item)
		return
	}
	var note *string
	if custody {
		n, nOK := groupNote(data["conditionNote"])
		if !nOK {
			badGroup(w)
			return
		}
		note = &n
	}
	h.groupQuery(w, r, `SELECT shopping.act_group_item($1,$2,$3,$4,$5,$6,$7,$8)`, subject, key, id, request, group, item, action, note)
}

func (h *Handler) groupDetails(w http.ResponseWriter, r *http.Request, id, request int64) {
	subject, ok := h.groupSubject(w, r, false)
	if !ok || !validGroupIDs(w, id, request) {
		return
	}
	h.groupQuery(w, r, `SELECT shopping.captain_group_item_details($1,$2,$3)`, subject, id, request)
}
func (h *Handler) confirmGroup(w http.ResponseWriter, r *http.Request, id, request int64) {
	subject, ok := h.groupSubject(w, r, false)
	if !ok || !validGroupIDs(w, id, request) {
		return
	}
	data, ok := groupFields(w, r, "commandId", "itemRevision", "proof")
	if !ok {
		return
	}
	key, k := groupCommand(data)
	item, i := groupRevision(data["itemRevision"])
	proof, p := data["proof"].(string)
	if !k || !i || !p || len(proof) != 8 || strings.Trim(proof, "0123456789ABCDEF") != "" {
		badGroup(w)
		return
	}
	h.groupQuery(w, r, `SELECT shopping.confirm_group_delivery($1,$2,$3,$4,$5,$6)`, subject, key, id, request, item, proof)
}
func (h *Handler) legacyGroups(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.groupSubject(w, r, true)
	if !ok {
		return
	}
	h.groupQuery(w, r, `SELECT shopping.list_legacy_groups($1)`, subject)
}
func (h *Handler) resolveLegacy(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := h.groupSubject(w, r, true)
	if !ok || !validGroupIDs(w, id) {
		return
	}
	data, ok := groupFields(w, r, "commandId", "revision", "conditionNote")
	if !ok {
		return
	}
	key, k := groupCommand(data)
	revision, v := groupRevision(data["revision"])
	note, n := groupNote(data["conditionNote"])
	if !k || !v || !n {
		badGroup(w)
		return
	}
	h.groupQuery(w, r, `SELECT shopping.resolve_legacy_group($1,$2,$3,$4,$5)`, subject, key, id, revision, note)
}

func (h *Handler) confirmLegacy(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := h.groupSubject(w, r, false)
	if !ok || !validGroupIDs(w, id) {
		return
	}
	data, ok := groupFields(w, r, "commandId", "revision")
	if !ok {
		return
	}
	key, k := groupCommand(data)
	revision, v := groupRevision(data["revision"])
	if !k || !v {
		badGroup(w)
		return
	}
	h.groupQuery(w, r, `SELECT shopping.confirm_legacy_delivery($1,$2,$3,$4)`, subject, key, id, revision)
}
