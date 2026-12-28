package content

import (
	"encoding/json"
	"net/http"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/content/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validPageKind(k httpapi.StorePageKind) bool {
	switch string(k) {
	case "about", "returns", "warranty", "faq", "privacy", "terms":
		return true
	}
	return false
}

func validPageText(s string) bool {
	return utf8.RuneCountInString(s) <= 8000 && s == strings.TrimSpace(s) &&
		!strings.ContainsRune(s, utf8.RuneError) &&
		strings.IndexFunc(s, func(r rune) bool { return unicode.IsControl(r) && r != '\n' }) < 0
}

func validStorePage(p httpapi.StorePage, id int64) bool {
	return p.StoreId == id && httpapi.ValidSafeID(p.Revision) && validPageKind(p.Kind) && !p.EffectiveAt.IsZero() &&
		validPageText(p.Arabic) && validPageText(p.English) &&
		((p.Status == "published" && p.Arabic != "") || (p.Status == "withdrawn" && p.Arabic == "" && p.English == ""))
}

func writeStorePages(w http.ResponseWriter, raw []byte, err error, valid func([]byte) bool) {
	w.Header().Set("Cache-Control", "no-store")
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
	if !valid(raw) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func validPages(raw []byte, id int64, kind httpapi.StorePageKind, public bool, limit int) bool {
	var pages []httpapi.StorePage
	if json.Unmarshal(raw, &pages) != nil || pages == nil || len(pages) > limit {
		return false
	}
	seen := map[httpapi.StorePageKind]bool{}
	var prior int64
	for _, p := range pages {
		if !validStorePage(p, id) || (public && p.Status != "published") {
			return false
		}
		if kind != "" {
			if p.Kind != kind || (prior != 0 && p.Revision >= prior) {
				return false
			}
			prior = p.Revision
		} else if seen[p.Kind] {
			return false
		}
		seen[p.Kind] = true
	}
	return true
}

func (a Content) ListPublicStorePages(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StorePages(r.Context(), queries.StorePagesParams{Target: id, PublicOnly: true})
	writeStorePages(w, raw, err, func(b []byte) bool { return validPages(b, id, "", true, 6) })
}

func (a Content) ListOwnedStorePages(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StorePages(r.Context(), queries.StorePagesParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id})
	writeStorePages(w, raw, err, func(b []byte) bool { return validPages(b, id, "", false, 6) })
}

func (a Content) ListOwnedStorePageHistory(w http.ResponseWriter, r *http.Request, id int64, kind httpapi.StorePageKind, p httpapi.ListOwnedStorePageHistoryParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	before := int64(0)
	values := r.URL.Query()["beforeRevision"]
	if p.BeforeRevision != nil {
		before = *p.BeforeRevision
	}
	if !httpapi.ValidSafeID(id) || !validPageKind(kind) || len(values) > 1 ||
		(len(values) == 1 && (!httpapi.ValidSafeID(before) || strconv.FormatInt(before, 10) != values[0])) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StorePageHistory(r.Context(), queries.StorePageHistoryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Kind: string(kind), BeforeRevision: before})
	writeStorePages(w, raw, err, func(b []byte) bool { return validPages(b, id, kind, false, 50) })
}

func (a Content) ChangeOwnedStorePage(w http.ResponseWriter, r *http.Request, id int64, kind httpapi.StorePageKind) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !validPageKind(kind) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 128<<10,
		[]string{"expectedRevision", "requestId", "status", "arabic", "english"}, nil)
	revision, revOK := f["expectedRevision"].(json.Number)
	expected, err := strconv.ParseInt(string(revision), 10, 64)
	requestID, keyOK := httpapi.ParseCanonicalUUID(f["requestId"])
	status, statusOK := f["status"].(string)
	ar, arOK := f["arabic"].(string)
	en, enOK := f["english"].(string)
	if !ok || !revOK || err != nil || expected < 0 || expected >= 9007199254740991 || !keyOK || !statusOK || !arOK || !enOK || !validPageText(ar) || !validPageText(en) ||
		!((status == "published" && ar != "") || (status == "withdrawn" && ar == "" && en == "")) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ChangeStorePage(r.Context(), queries.ChangeStorePageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Kind: string(kind), Expected: expected,
		RequestID: pgtype.UUID{Bytes: requestID, Valid: true}, Status: status, Arabic: ar, English: en})
	writeStorePages(w, raw, err, func(b []byte) bool {
		var p httpapi.StorePage
		return json.Unmarshal(b, &p) == nil && validStorePage(p, id) && p.Kind == kind && p.Revision == expected+1 &&
			string(p.Status) == status && p.Arabic == ar && p.English == en
	})
}
