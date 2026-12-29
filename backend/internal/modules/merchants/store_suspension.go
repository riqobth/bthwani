package merchants

import (
	"net/http"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type storeSuspension struct {
	StoreID  int64   `json:"storeId"`
	Revision string  `json:"revision"`
	State    string  `json:"state"`
	Reason   *string `json:"reason"`
}

var storeSuspensionFields = []string{"storeId", "revision", "state", "reason"}
var nullableStoreSuspensionFields = map[string]bool{"reason": true}

func validSuspensionReason(s string) bool {
	trimmed := strings.TrimFunc(s, func(r rune) bool { return unicode.IsSpace(r) || r == '\ufeff' })
	return s != "" && s == trimmed && utf8.RuneCountInString(s) <= 500 && strings.IndexFunc(s, unicode.IsControl) < 0
}
func validStoreSuspension(v storeSuspension, id int64) bool {
	revision, ok := preparationRevision(v.Revision)
	if !ok || v.StoreID != id || (v.State != "active" && v.State != "suspended") {
		return false
	}
	if revision == 0 {
		return v.State == "active" && v.Reason == nil
	}
	return v.Reason != nil && validSuspensionReason(*v.Reason)
}
func (a Merchants) GetOperatorStoreSuspension(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorStoreSuspension(r.Context(), queries.OperatorStoreSuspensionParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id})
	writeThresholdResult(w, raw, err, storeSuspensionFields, nullableStoreSuspensionFields, func(v storeSuspension) bool { return validStoreSuspension(v, id) })
}
func (a Merchants) SetStoreSuspension(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "revision", "state", "reason")
	key, keyOK := httpapi.ParseCanonicalUUID(f["requestId"])
	rev, _ := f["revision"].(string)
	expected, revOK := preparationRevision(rev)
	state, stateOK := f["state"].(string)
	reason, reasonOK := f["reason"].(string)
	if !ok || !keyOK || !revOK || expected >= 9007199254740991 || !stateOK || (state != "active" && state != "suspended") || !reasonOK || !validSuspensionReason(reason) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SetStoreSuspension(r.Context(), queries.SetStoreSuspensionParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, RequestKey: pgtype.UUID{Bytes: key, Valid: true}, Expected: expected, State: state, Reason: reason})
	value, status := decodeThresholdResponse(raw, err, storeSuspensionFields, nullableStoreSuspensionFields, func(v storeSuspension) bool { return validStoreSuspension(v, id) })
	if status != 200 {
		httpapi.WriteError(w, status)
		return
	}
	revision, _ := preparationRevision(value.Revision)
	if revision != expected+1 || value.State != state || value.Reason == nil || *value.Reason != reason {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, value)
}
