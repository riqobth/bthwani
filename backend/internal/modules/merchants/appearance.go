package merchants

import (
	"encoding/json"
	"net/http"
	"regexp"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var appearanceColor = regexp.MustCompile(`^#[0-9A-F]{6}$`)

func decodeAppearance(r *http.Request) (httpapi.StoreAppearanceChange, int64, pgtype.Int8, bool) {
	var out httpapi.StoreAppearanceChange
	var restore pgtype.Int8
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 2048, []string{"revision", "command"}, []string{"value", "restoreRevision"})
	if !ok {
		return out, 0, restore, false
	}
	revision, rok := fields["revision"].(string)
	command, cok := fields["command"].(string)
	n, err := strconv.ParseInt(revision, 10, 64)
	if !rok || !cok || err != nil || n < 0 || strconv.FormatInt(n, 10) != revision {
		return out, 0, restore, false
	}
	out.Revision = revision
	out.Command = command
	if command != "save" && command != "submit" && command != "publish" && command != "return" && command != "restore" {
		return out, 0, restore, false
	}
	if v, exists := fields["value"]; exists {
		obj, valid := v.(map[string]any)
		if !valid || len(obj) != 2 {
			return out, 0, restore, false
		}
		template, tok := obj["template"].(string)
		color, col := obj["accent"].(string)
		t := httpapi.StoreAppearanceTemplate(template)
		if !tok || !col || !t.Valid() || !appearanceColor.MatchString(color) {
			return out, 0, restore, false
		}
		out.Value = &httpapi.StoreAppearance{Template: t, Accent: color}
	}
	if v, exists := fields["restoreRevision"]; exists {
		s, valid := v.(string)
		num, e := strconv.ParseInt(s, 10, 64)
		if !valid || e != nil || num < 1 || strconv.FormatInt(num, 10) != s {
			return out, 0, restore, false
		}
		restore = pgtype.Int8{Int64: num, Valid: true}
	}
	if (command == "save") != (out.Value != nil) || (command == "restore") != restore.Valid {
		return out, 0, restore, false
	}
	return out, n, restore, true
}

func writeAppearance(w http.ResponseWriter, raw []byte, err error, public bool) {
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
	if public {
		var value httpapi.StoreAppearance
		if json.Unmarshal(raw, &value) != nil || !value.Template.Valid() || !appearanceColor.MatchString(value.Accent) {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, value)
	} else {
		var value httpapi.StoreAppearanceState
		if json.Unmarshal(raw, &value) != nil || !value.State.Valid() || !value.Draft.Template.Valid() || !appearanceColor.MatchString(value.Draft.Accent) || value.History == nil {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, value)
	}
}

func (a Merchants) appearanceSubject(w http.ResponseWriter, r *http.Request, id int64, operator bool) (pgtype.UUID, bool) {
	var subject pgtype.UUID
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return subject, false
	}
	require := a.requireSubject
	if operator {
		require = a.requireOperator
	}
	s, ok := require(w, r)
	if !ok {
		return subject, false
	}
	return pgtype.UUID{Bytes: s, Valid: true}, true
}
func (a Merchants) readAppearance(w http.ResponseWriter, r *http.Request, id int64, operator bool) {
	subject, ok := a.appearanceSubject(w, r, id, operator)
	if !ok {
		return
	}
	raw, err := a.queries.ReadStoreAppearance(r.Context(), queries.ReadStoreAppearanceParams{Subject: subject, Target: id, OperatorMode: operator})
	writeAppearance(w, raw, err, false)
}
func (a Merchants) changeAppearance(w http.ResponseWriter, r *http.Request, id int64, operator bool) {
	subject, ok := a.appearanceSubject(w, r, id, operator)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, revision, restore, ok := decodeAppearance(r)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	if !operator && (input.Command == "publish" || input.Command == "return" || input.Command == "restore") {
		httpapi.WriteError(w, 403)
		return
	}
	var value []byte
	if input.Value != nil {
		var err error
		value, err = json.Marshal(input.Value)
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
	}
	raw, err := a.queries.ChangeStoreAppearance(r.Context(), queries.ChangeStoreAppearanceParams{
		Subject: subject, Target: id, OperatorMode: operator, Expected: revision, Command: string(input.Command), Value: value, Restore: restore,
	})
	writeAppearance(w, raw, err, false)
}
func (a Merchants) GetMerchantStoreAppearance(w http.ResponseWriter, r *http.Request, id int64) {
	a.readAppearance(w, r, id, false)
}
func (a Merchants) ChangeMerchantStoreAppearance(w http.ResponseWriter, r *http.Request, id int64) {
	a.changeAppearance(w, r, id, false)
}
func (a Merchants) GetOperatorStoreAppearance(w http.ResponseWriter, r *http.Request, id int64) {
	a.readAppearance(w, r, id, true)
}
func (a Merchants) ChangeOperatorStoreAppearance(w http.ResponseWriter, r *http.Request, id int64) {
	a.changeAppearance(w, r, id, true)
}
func (a Merchants) GetPublicStoreAppearance(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublicStoreAppearance(r.Context(), id)
	writeAppearance(w, raw, err, true)
}
