package merchants

import (
	"encoding/json"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5/pgtype"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Merchants) PreviewStoreSchedule(w http.ResponseWriter, r *http.Request, store int64) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 32768,
		[]string{"scheduleEnabled", "weeklyHours", "closedDates", "instant"}, nil)
	enabled, enabledOK := fields["scheduleEnabled"].(bool)
	instantText, instantOK := fields["instant"].(string)
	instant, err := time.Parse(time.RFC3339, instantText)
	hours, hoursOK := decodeWeeklyHours(fields["weeklyHours"])
	dates, datesOK := decodeScheduleClosureDates(fields["closedDates"])
	if !ok || !enabledOK || !instantOK || err != nil || !hoursOK || !datesOK {
		httpapi.WriteError(w, 400)
		return
	}
	if _, linked := a.requireLinkedPersonID(w, r, subject); !linked {
		return
	}
	hoursJSON, err := json.Marshal(hours)
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	datesJSON, err := json.Marshal(dates)
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PreviewStoreSchedule(r.Context(), merchantsqueries.PreviewStoreScheduleParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: store, Enabled: enabled,
		Hours: hoursJSON, Closures: datesJSON, Instant: pgtype.Timestamptz{Time: instant, Valid: true},
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "404":
		httpapi.WriteError(w, 404)
	case "400":
		httpapi.WriteError(w, 400)
	default:
		var result struct {
			SavedOpen    *bool  `json:"savedOpen"`
			ProposedOpen *bool  `json:"proposedOpen"`
			Revision     string `json:"revision"`
		}
		if json.Unmarshal(raw, &result) != nil || result.SavedOpen == nil || result.ProposedOpen == nil || result.Revision == "" {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, result)
	}
}
