package fulfillment

import (
	"encoding/json"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validReminderDate(value string) (time.Time, bool) {
	date, err := time.Parse("2006-01-02", value)
	return date, err == nil && value >= "1900-01-01" && value <= "2090-12-31"
}
func (a Fulfillment) reminder(w http.ResponseWriter, r *http.Request, write bool) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	p := queries.CaptainMaintenanceReminderParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, WriteReminder: write}
	var input httpapi.UpdateCaptainMaintenanceReminderInput
	if write {
		if !httpapi.ValidJSONContentType(r) {
			httpapi.WriteError(w, 400)
			return
		}
		fields, ok := httpapi.DecodeNullableObjectFields(r.Body, 1024, []string{"nextDue"}, "revision", "nextDue")
		revision, valid := httpapi.ParseStrictInt64(fields["revision"], 0, 9007199254740990)
		if !ok || !valid {
			httpapi.WriteError(w, 400)
			return
		}
		input.Revision = revision
		if fields["nextDue"] != nil {
			value, ok := fields["nextDue"].(string)
			date, valid := validReminderDate(value)
			if !ok || !valid {
				httpapi.WriteError(w, 400)
				return
			}
			input.NextDue = &value
			p.NextDue = pgtype.Date{Time: date, Valid: true}
		}
		p.ExpectedRevision = pgtype.Int8{Int64: revision, Valid: true}
	}
	raw, err := a.queries.CaptainMaintenanceReminder(r.Context(), p)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "", "null":
		httpapi.WriteError(w, 404)
		return
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var out httpapi.CaptainMaintenanceReminder
	if json.Unmarshal(raw, &out) != nil || !httpapi.ValidSafeID(out.CaptainPersonId) || out.Revision < 0 ||
		out.Revision > 9007199254740991 || (out.Revision == 0 && out.NextDue != nil) {
		httpapi.WriteError(w, 503)
		return
	}
	if out.NextDue != nil {
		if _, valid := validReminderDate(*out.NextDue); !valid {
			httpapi.WriteError(w, 503)
			return
		}
	}
	if write && ((input.NextDue == nil) != (out.NextDue == nil) || (input.NextDue != nil && *input.NextDue != *out.NextDue) ||
		(out.Revision != input.Revision && out.Revision != input.Revision+1)) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
func (a Fulfillment) GetCaptainMaintenanceReminder(w http.ResponseWriter, r *http.Request) {
	a.reminder(w, r, false)
}
func (a Fulfillment) UpdateCaptainMaintenanceReminder(w http.ResponseWriter, r *http.Request) {
	a.reminder(w, r, true)
}
