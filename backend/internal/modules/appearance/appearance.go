package appearance

import (
	"encoding/json"
	"net/http"
	"regexp"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/appearance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var color = regexp.MustCompile(`^#[0-9A-F]{6}$`)

func validApp(app string) bool {
	return app == "customer" || app == "merchant" || app == "captain" || app == "operator"
}
func revision(v any) (int64, bool) {
	s, ok := v.(string)
	if !ok {
		return 0, false
	}
	n, e := strconv.ParseInt(s, 10, 64)
	return n, e == nil && n >= 0 && strconv.FormatInt(n, 10) == s
}
func write(w http.ResponseWriter, raw []byte, err error) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "", "null", "404":
		httpapi.WriteError(w, 404)
	case "400":
		httpapi.WriteError(w, 400)
	case "403":
		httpapi.WriteError(w, 403)
	case "409":
		httpapi.WriteError(w, 409)
	default:
		if !json.Valid(raw) {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, json.RawMessage(raw))
	}
}
func (a *Appearance) GetApplicationAppearance(w http.ResponseWriter, r *http.Request, app string) {
	if !validApp(app) {
		httpapi.WriteError(w, 404)
		return
	}
	raw, e := a.queries.Public(r.Context(), app)
	write(w, raw, e)
}
func (a *Appearance) GetOperatorApplicationAppearance(w http.ResponseWriter, r *http.Request, app string) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !validApp(app) {
		httpapi.WriteError(w, 404)
		return
	}
	raw, e := a.queries.State(r.Context(), queries.StateParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, App: app})
	write(w, raw, e)
}
func decodeChange(r *http.Request, app string) (queries.ChangeParams, bool) {
	var p queries.ChangeParams
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 2048, []string{"revision", "command"}, []string{"value", "restoreRevision"})
	if !ok {
		return p, false
	}
	p.Revision, ok = revision(fields["revision"])
	if !ok {
		return p, false
	}
	p.Command, ok = fields["command"].(string)
	if !ok {
		return p, false
	}
	p.App = app
	switch p.Command {
	case "save":
		v, yes := fields["value"].(map[string]any)
		if !yes || (len(v) != 2 && len(v) != 3) {
			return p, false
		}
		for key := range v {
			if key != "accent" && key != "personalAllowed" && key != "font" {
				return p, false
			}
		}
		if f, exists := v["font"]; exists {
			name, yes := f.(string)
			if !yes || (name != "readex" && name != "ibm-plex" && name != "cairo") {
				return p, false
			}
		}
		c, cok := v["accent"].(string)
		allowed, aok := v["personalAllowed"].(bool)
		if !cok || !color.MatchString(c) || !aok || (app != "merchant" && allowed) {
			return p, false
		}
		p.Value, _ = json.Marshal(v)
		if _, exists := fields["restoreRevision"]; exists {
			return p, false
		}
	case "publish":
		if _, exists := fields["value"]; exists {
			return p, false
		}
		if _, exists := fields["restoreRevision"]; exists {
			return p, false
		}
	case "restore":
		if _, exists := fields["value"]; exists {
			return p, false
		}
		n, valid := revision(fields["restoreRevision"])
		if !valid || n < 1 {
			return p, false
		}
		p.Restore = pgtype.Int8{Int64: n, Valid: true}
	default:
		return p, false
	}
	return p, true
}
func (a *Appearance) ChangeOperatorApplicationAppearance(w http.ResponseWriter, r *http.Request, app string) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !validApp(app) {
		httpapi.WriteError(w, 404)
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	p, ok := decodeChange(r, app)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	p.Subject = pgtype.UUID{Bytes: subject, Valid: true}
	raw, e := a.queries.Change(r.Context(), p)
	write(w, raw, e)
}
func (a *Appearance) GetPersonalAppearance(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	raw, e := a.queries.Personal(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	write(w, raw, e)
}
func (a *Appearance) ChangePersonalAppearance(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeNullableObjectFields(r.Body, 1024, []string{"accent"}, "revision", "accent")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	rev, ok := revision(fields["revision"])
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	var accent pgtype.Text
	if fields["accent"] != nil {
		c, yes := fields["accent"].(string)
		if !yes || !color.MatchString(c) {
			httpapi.WriteError(w, 400)
			return
		}
		accent = pgtype.Text{String: c, Valid: true}
	}
	raw, e := a.queries.ChangePersonal(r.Context(), queries.ChangePersonalParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Revision: rev, Accent: accent})
	write(w, raw, e)
}

func (a *Appearance) GetStoreDefaults(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	raw, e := a.queries.State(r.Context(), queries.StateParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, App: "stores"})
	write(w, raw, e)
}
func (a *Appearance) ChangeStoreDefaults(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 2048, []string{"revision", "command"}, []string{"value", "restoreRevision"})
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	p := queries.ChangeParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, App: "stores"}
	p.Revision, ok = revision(fields["revision"])
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	p.Command, ok = fields["command"].(string)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	switch p.Command {
	case "save":
		v, yes := fields["value"].(map[string]any)
		if !yes || len(v) != 2 {
			httpapi.WriteError(w, 400)
			return
		}
		t, tok := v["template"].(string)
		c, cok := v["accent"].(string)
		if !tok || !cok || !httpapi.StoreAppearanceTemplate(t).Valid() || !color.MatchString(c) {
			httpapi.WriteError(w, 400)
			return
		}
		if _, exists := fields["restoreRevision"]; exists {
			httpapi.WriteError(w, 400)
			return
		}
		p.Value, _ = json.Marshal(v)
	case "publish", "restore":
		if _, exists := fields["value"]; exists {
			httpapi.WriteError(w, 400)
			return
		}
		if p.Command == "restore" {
			n, yes := revision(fields["restoreRevision"])
			if !yes || n < 1 {
				httpapi.WriteError(w, 400)
				return
			}
			p.Restore = pgtype.Int8{Int64: n, Valid: true}
		} else if _, exists := fields["restoreRevision"]; exists {
			httpapi.WriteError(w, 400)
			return
		}
	default:
		httpapi.WriteError(w, 400)
		return
	}
	raw, e := a.queries.Change(r.Context(), p)
	write(w, raw, e)
}
