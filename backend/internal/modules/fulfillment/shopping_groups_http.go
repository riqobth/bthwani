package fulfillment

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

// writeGroupResult writes the JSON response from a scoped shopping group RPC.
func writeGroupResult(w http.ResponseWriter, result []byte, err error) {
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && (len(result) == 0 || string(result) == "null")) {
		http.Error(w, "not found", http.StatusNotFound)
		return
	}
	if err != nil {
		writeGroupFailure(w, err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(json.RawMessage(result))
}

func (h *groupHandler) groupSubject(w http.ResponseWriter, r *http.Request, operator bool) (uuid.UUID, bool) {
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
func groupRevision(v any) (int64, bool) { return httpapi.ParseStrictInt64(v, 1, 9007199254740990) }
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

func (h *groupHandler) listGroups(w http.ResponseWriter, r *http.Request, audience string) {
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
		result, err := h.groups.ListGroupCandidates(r.Context(), subject, before)
		writeGroupResult(w, result, err)
	case "ready":
		result, err := h.groups.ListGroupReadyRequests(r.Context(), subject, before)
		writeGroupResult(w, result, err)
	case "operator":
		result, err := h.groups.ListGroups(r.Context(), subject, "operator", before)
		writeGroupResult(w, result, err)
	case "captain":
		result, err := h.groups.ListGroups(r.Context(), subject, "captain", before)
		writeGroupResult(w, result, err)
	}
}

func (h *groupHandler) createGroup(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.groupSubject(w, r, true)
	if !ok {
		return
	}
	data, ok := groupFields(w, r, "commandId", "captainPersonId", "vehicleId", "selectionRevision", "identityRevision", "requests")
	if !ok {
		return
	}
	key, k := httpapi.ParseCanonicalUUID(data["commandId"])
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
	result, err := h.groups.CreateGroup(r.Context(), subject, key, captain, vehicle, selection, identity, encoded)
	writeGroupResult(w, result, err)
}

func (h *groupHandler) respondGroup(w http.ResponseWriter, r *http.Request, id int64, action string) {
	subject, ok := h.groupSubject(w, r, action == "cancel")
	if !ok || !validGroupIDs(w, id) {
		return
	}
	data, ok := groupFields(w, r, "commandId", "revision")
	if !ok {
		return
	}
	key, k := httpapi.ParseCanonicalUUID(data["commandId"])
	rev, v := groupRevision(data["revision"])
	if !k || !v {
		badGroup(w)
		return
	}
	result, err := h.groups.RespondGroup(r.Context(), subject, key, id, rev, action)
	writeGroupResult(w, result, err)
}

func (h *groupHandler) groupItemAction(w http.ResponseWriter, r *http.Request, id, request int64, action string) {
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
	key, k := httpapi.ParseCanonicalUUID(data["commandId"])
	group, g := groupRevision(data["groupRevision"])
	item, i := groupRevision(data["itemRevision"])
	if !k || !g || !i {
		badGroup(w)
		return
	}
	if action == "cancel_item" {
		result, err := h.groups.CancelGroupItem(r.Context(), subject, key, id, request, group, item)
		writeGroupResult(w, result, err)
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
	result, err := h.groups.ActGroupItem(r.Context(), subject, key, id, request, group, item, action, note)
	writeGroupResult(w, result, err)
}

func (h *groupHandler) groupDetails(w http.ResponseWriter, r *http.Request, id, request int64) {
	subject, ok := h.groupSubject(w, r, false)
	if !ok || !validGroupIDs(w, id, request) {
		return
	}
	result, err := h.groups.CaptainGroupItemDetails(r.Context(), subject, id, request)
	writeGroupResult(w, result, err)
}
func (h *groupHandler) confirmGroup(w http.ResponseWriter, r *http.Request, id, request int64) {
	subject, ok := h.groupSubject(w, r, false)
	if !ok || !validGroupIDs(w, id, request) {
		return
	}
	data, ok := groupFields(w, r, "commandId", "itemRevision", "proof")
	if !ok {
		return
	}
	key, k := httpapi.ParseCanonicalUUID(data["commandId"])
	item, i := groupRevision(data["itemRevision"])
	proof, p := data["proof"].(string)
	if !k || !i || !p || len(proof) != 8 || strings.Trim(proof, "0123456789ABCDEF") != "" {
		badGroup(w)
		return
	}
	result, err := h.groups.ConfirmGroupDelivery(r.Context(), subject, key, id, request, item, proof)
	writeGroupResult(w, result, err)
}
func (h *groupHandler) legacyGroups(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.groupSubject(w, r, true)
	if !ok {
		return
	}
	result, err := h.groups.ListLegacyGroups(r.Context(), subject)
	writeGroupResult(w, result, err)
}
func (h *groupHandler) resolveLegacy(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := h.groupSubject(w, r, true)
	if !ok || !validGroupIDs(w, id) {
		return
	}
	data, ok := groupFields(w, r, "commandId", "revision", "conditionNote")
	if !ok {
		return
	}
	key, k := httpapi.ParseCanonicalUUID(data["commandId"])
	revision, v := groupRevision(data["revision"])
	note, n := groupNote(data["conditionNote"])
	if !k || !v || !n {
		badGroup(w)
		return
	}
	result, err := h.groups.ResolveLegacyGroup(r.Context(), subject, key, id, revision, note)
	writeGroupResult(w, result, err)
}

func (h *groupHandler) confirmLegacy(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := h.groupSubject(w, r, false)
	if !ok || !validGroupIDs(w, id) {
		return
	}
	data, ok := groupFields(w, r, "commandId", "revision")
	if !ok {
		return
	}
	key, k := httpapi.ParseCanonicalUUID(data["commandId"])
	revision, v := groupRevision(data["revision"])
	if !k || !v {
		badGroup(w)
		return
	}
	result, err := h.groups.ConfirmLegacyDelivery(r.Context(), subject, key, id, revision)
	writeGroupResult(w, result, err)
}

func writeGroupFailure(w http.ResponseWriter, err error) {
	code, ok := httpapi.PGErrorCode(err)
	switch {
	case ok && (code == "PT409" || code == "40001"):
		http.Error(w, "conflict", http.StatusConflict)
	case ok && code == "22023":
		http.Error(w, "invalid request", http.StatusBadRequest)
	case ok && code == "42501":
		http.Error(w, "forbidden", http.StatusForbidden)
	default:
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
	}
}
