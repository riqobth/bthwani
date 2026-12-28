package merchants

import (
	"encoding/base64"
	"encoding/json"
	"net/http"
	"regexp"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/platform/mediaimage"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var storeMediaDigest = regexp.MustCompile(`^[0-9a-f]{64}$`)

type storeMediaInput struct {
	revision int64
	command  string
	value    []byte
	image    []byte
	restore  pgtype.Int8
}

func decodeStoreMedia(r *http.Request) (storeMediaInput, bool) {
	var out storeMediaInput
	f, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 2800000, []string{"revision", "command"},
		[]string{"kind", "alt", "rightsReference", "rightsConfirmed", "base64", "restoreRevision"})
	if !ok {
		return out, false
	}
	rev, rok := f["revision"].(string)
	command, cok := f["command"].(string)
	n, err := strconv.ParseInt(rev, 10, 64)
	if !rok || !cok || err != nil || n < 0 || strconv.FormatInt(n, 10) != rev {
		return out, false
	}
	out.revision = n
	out.command = command
	switch command {
	case "upload":
		if len(f) != 7 {
			return out, false
		}
		kind, kok := f["kind"].(string)
		alt, aok := f["alt"].(string)
		rights, rok := f["rightsReference"].(string)
		confirmed, cok := f["rightsConfirmed"].(bool)
		encoded, eok := f["base64"].(string)
		if !kok || !aok || !rok || !cok || !eok || !confirmed || (kind != "logo" && kind != "cover") ||
			alt == "" || rights == "" || !httpapi.ValidTextField(alt, 120) || !httpapi.ValidTextField(rights, 240) || len(encoded) > 2796204 {
			return out, false
		}
		raw, err := base64.StdEncoding.Strict().DecodeString(encoded)
		if err != nil || base64.StdEncoding.EncodeToString(raw) != encoded {
			return out, false
		}
		var valid bool
		if kind == "logo" {
			out.image, valid = mediaimage.SanitizeIcon(raw)
		} else {
			out.image, valid = mediaimage.Sanitize(raw)
		}
		if !valid {
			return out, false
		}
		out.value, err = json.Marshal(map[string]any{"kind": kind, "alt": alt, "rightsReference": rights, "rightsConfirmed": true})
		if err != nil {
			return out, false
		}
	case "remove":
		kind, ok := f["kind"].(string)
		if len(f) != 3 || !ok || (kind != "logo" && kind != "cover") {
			return out, false
		}
		out.value, _ = json.Marshal(map[string]string{"kind": kind})
	case "submit", "publish", "return":
		if len(f) != 2 {
			return out, false
		}
	case "restore":
		rev, ok := f["restoreRevision"].(string)
		n, err := strconv.ParseInt(rev, 10, 64)
		if len(f) != 3 || !ok || err != nil || n < 1 || strconv.FormatInt(n, 10) != rev {
			return out, false
		}
		out.restore = pgtype.Int8{Int64: n, Valid: true}
	default:
		return out, false
	}
	return out, true
}

func writeStoreMedia(w http.ResponseWriter, raw []byte, err error) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "", "null", "404":
		httpapi.WriteError(w, 404)
		return
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var state httpapi.StoreMediaState
	if json.Unmarshal(raw, &state) != nil || (state.State != "draft" && state.State != "submitted" && state.State != "published") || state.History == nil || !validStoreMediaDraft(state.Draft) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, state)
}

func validStoreMediaDraft(draft httpapi.StoreMediaDraft) bool {
	for kind, asset := range map[string]*httpapi.StoreMediaDraftAsset{"logo": draft.Logo, "cover": draft.Cover} {
		if asset == nil {
			continue
		}
		if len(asset.Preview) > 2800000 || !httpapi.ValidTextField(asset.Alt, 120) || !httpapi.ValidTextField(asset.RightsReference, 240) {
			return false
		}
		data, err := base64.StdEncoding.Strict().DecodeString(asset.Preview)
		if err != nil || mediaimage.Digest(data) != asset.Digest || !mediaimage.ValidStored(data, kind == "logo") {
			return false
		}
	}
	return true
}

func (a Merchants) readStoreMedia(w http.ResponseWriter, r *http.Request, id int64, operator bool) {
	subject, ok := a.appearanceSubject(w, r, id, operator)
	if !ok {
		return
	}
	raw, err := a.queries.ReadStoreMedia(r.Context(), queries.ReadStoreMediaParams{Subject: subject, Target: id, OperatorMode: operator})
	writeStoreMedia(w, raw, err)
}
func (a Merchants) changeStoreMedia(w http.ResponseWriter, r *http.Request, id int64, operator bool) {
	subject, ok := a.appearanceSubject(w, r, id, operator)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, ok := decodeStoreMedia(r)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	if (!operator && (input.command == "publish" || input.command == "return" || input.command == "restore")) ||
		(operator && (input.command == "upload" || input.command == "remove" || input.command == "submit")) {
		httpapi.WriteError(w, 403)
		return
	}
	raw, err := a.queries.ChangeStoreMedia(r.Context(), queries.ChangeStoreMediaParams{
		Subject: subject, Target: id, OperatorMode: operator, Expected: input.revision, Command: input.command,
		Value: input.value, Image: input.image, Restore: input.restore,
	})
	writeStoreMedia(w, raw, err)
}
func (a Merchants) GetMerchantStoreMedia(w http.ResponseWriter, r *http.Request, id int64) {
	a.readStoreMedia(w, r, id, false)
}
func (a Merchants) ChangeMerchantStoreMedia(w http.ResponseWriter, r *http.Request, id int64) {
	a.changeStoreMedia(w, r, id, false)
}
func (a Merchants) GetOperatorStoreMedia(w http.ResponseWriter, r *http.Request, id int64) {
	a.readStoreMedia(w, r, id, true)
}
func (a Merchants) GetOperatorStoreMediaRevision(w http.ResponseWriter, r *http.Request, id int64, revision string) {
	subject, ok := a.appearanceSubject(w, r, id, true)
	if !ok {
		return
	}
	n, err := strconv.ParseInt(revision, 10, 64)
	if err != nil || n < 1 || strconv.FormatInt(n, 10) != revision {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreMediaRevision(r.Context(), queries.StoreMediaRevisionParams{Subject: subject, Target: id, Revision: n})
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	var result httpapi.StoreMediaRevision
	if json.Unmarshal(raw, &result) != nil || result.Revision != revision || !validStoreMediaDraft(result.Draft) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}
func (a Merchants) ChangeOperatorStoreMedia(w http.ResponseWriter, r *http.Request, id int64) {
	a.changeStoreMedia(w, r, id, true)
}

func (a Merchants) ListPublicStoreMedia(w http.ResponseWriter, r *http.Request, ids string) {
	parts := strings.Split(ids, ",")
	if len(parts) < 1 || len(parts) > 50 {
		httpapi.WriteError(w, 400)
		return
	}
	targets := make([]int64, 0, len(parts))
	seen := map[int64]bool{}
	for _, part := range parts {
		id, err := strconv.ParseInt(part, 10, 64)
		if err != nil || !httpapi.ValidSafeID(id) || strconv.FormatInt(id, 10) != part || seen[id] {
			httpapi.WriteError(w, 400)
			return
		}
		seen[id] = true
		targets = append(targets, id)
	}
	raw, err := a.queries.PublicStoreMedia(r.Context(), targets)
	w.Header().Set("Cache-Control", "no-store")
	var rows []httpapi.PublicStoreMedia
	if err != nil || json.Unmarshal(raw, &rows) != nil || rows == nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, rows)
}
func (a Merchants) GetPublicStoreMediaImage(w http.ResponseWriter, r *http.Request, id int64, kind, digest string) {
	if !httpapi.ValidSafeID(id) || (kind != "logo" && kind != "cover") || !storeMediaDigest.MatchString(digest) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.PublicStoreMediaImage(r.Context(), queries.PublicStoreMediaImageParams{Target: id, Kind: kind, Digest: digest})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(data) == 0 || mediaimage.Digest(data) != digest || !mediaimage.ValidStored(data, kind == "logo") {
		httpapi.WriteError(w, 404)
		return
	}
	if kind == "logo" {
		w.Header().Set("Content-Type", "image/png")
	} else {
		w.Header().Set("Content-Type", "image/jpeg")
	}
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	_, _ = w.Write(data)
}
