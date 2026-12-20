package fulfillment

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validSchedule(s httpapi.MaintenanceSchedule) bool {
	date, err := time.Parse("2006-01-02", s.NextDue)
	return httpapi.ValidSafeID(s.Id) && httpapi.ValidSafeID(s.CaptainPersonId) && httpapi.ValidSafeID(s.VehicleRevision) &&
		httpapi.ValidSafeID(s.Revision) && s.IntervalDays >= 1 && s.IntervalDays <= 3650 && err == nil && date.Year() >= 1900 &&
		(s.LastMaintenanceId == nil || httpapi.ValidSafeID(*s.LastMaintenanceId)) &&
		(s.Category == "service" || s.Category == "repair" || s.Category == "tyres" || s.Category == "other") &&
		(s.VehicleType == "bicycle" || s.VehicleType == "motorcycle" || s.VehicleType == "car" || s.VehicleType == "van") &&
		s.PlateNumber != "" && httpapi.ValidTextField(s.PlateNumber, 32) && s.MakeModel != "" && httpapi.ValidTextField(s.MakeModel, 80)
}
func scheduleResponse(w http.ResponseWriter, raw []byte, err error) bool {
	if err != nil {
		httpapi.WriteError(w, 503)
		return false
	}
	switch string(raw) {
	case "", "null", "404":
		httpapi.WriteError(w, 404)
		return false
	case "400":
		httpapi.WriteError(w, 400)
		return false
	case "409":
		httpapi.WriteError(w, 409)
		return false
	}
	return true
}
func (a Fulfillment) ListMaintenanceSchedules(w http.ResponseWriter, r *http.Request, p httpapi.ListMaintenanceSchedulesParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !validInspectionCursor(p.Before) {
		httpapi.WriteError(w, 400)
		return
	}
	var before pgtype.Int8
	if p.Before != nil {
		before = pgtype.Int8{Int64: *p.Before, Valid: true}
	}
	raw, err := a.queries.MaintenanceSchedulePage(r.Context(), queries.MaintenanceSchedulePageParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeID: before})
	if !scheduleResponse(w, raw, err) {
		return
	}
	var rows []httpapi.MaintenanceSchedule
	if json.Unmarshal(raw, &rows) != nil || rows == nil || len(rows) > 100 {
		httpapi.WriteError(w, 503)
		return
	}
	seen := map[int64]bool{}
	for _, s := range rows {
		if !validSchedule(s) || seen[s.Id] || (p.Before != nil && s.Id >= *p.Before) {
			httpapi.WriteError(w, 503)
			return
		}
		seen[s.Id] = true
	}
	httpapi.WriteJSON(w, 200, rows)
}
func (a Fulfillment) CommandMaintenanceSchedule(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	rawBody, err := io.ReadAll(io.LimitReader(r.Body, 4097))
	if err != nil || len(rawBody) > 4096 {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(bytes.NewReader(rawBody), 4096, []string{"requestId", "action"},
		[]string{"captainPersonId", "vehicleRevision", "category", "intervalDays", "nextDue", "scheduleId", "revision", "maintenanceId"})
	var b httpapi.MaintenanceScheduleInput
	if !ok || json.Unmarshal(rawBody, &b) != nil || uuid.UUID(b.RequestId) == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	p := queries.MaintenanceScheduleCommandParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestID: pgtype.UUID{Bytes: b.RequestId, Valid: true}, Action: string(b.Action)}
	switch b.Action {
	case "create":
		if len(fields) != 7 || b.CaptainPersonId == nil || !httpapi.ValidSafeID(*b.CaptainPersonId) || b.VehicleRevision == nil || !httpapi.ValidSafeID(*b.VehicleRevision) ||
			b.Category == nil || (*b.Category != "service" && *b.Category != "repair" && *b.Category != "tyres" && *b.Category != "other") ||
			b.IntervalDays == nil || *b.IntervalDays < 1 || *b.IntervalDays > 3650 || b.NextDue == nil {
			httpapi.WriteError(w, 400)
			return
		}
		date, err := time.Parse("2006-01-02", *b.NextDue)
		if err != nil || *b.NextDue < "1900-01-01" || *b.NextDue > "2090-12-31" {
			httpapi.WriteError(w, 400)
			return
		}
		p.Captain = pgtype.Int8{Int64: *b.CaptainPersonId, Valid: true}
		p.VehicleRevision = pgtype.Int8{Int64: *b.VehicleRevision, Valid: true}
		p.Category = pgtype.Text{String: string(*b.Category), Valid: true}
		p.IntervalDays = pgtype.Int4{Int32: *b.IntervalDays, Valid: true}
		p.NextDue = pgtype.Date{Time: date, Valid: true}
	case "pause", "resume", "complete":
		size := 4
		if b.Action == "complete" {
			size = 5
		}
		if len(fields) != size || b.ScheduleId == nil || !httpapi.ValidSafeID(*b.ScheduleId) || b.Revision == nil || !httpapi.ValidSafeID(*b.Revision) ||
			(b.Action == "complete" && (b.MaintenanceId == nil || !httpapi.ValidSafeID(*b.MaintenanceId))) {
			httpapi.WriteError(w, 400)
			return
		}
		p.ScheduleID = pgtype.Int8{Int64: *b.ScheduleId, Valid: true}
		p.ExpectedRevision = pgtype.Int8{Int64: *b.Revision, Valid: true}
		if b.MaintenanceId != nil {
			p.MaintenanceID = pgtype.Int8{Int64: *b.MaintenanceId, Valid: true}
		}
	default:
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.MaintenanceScheduleCommand(r.Context(), p)
	if !scheduleResponse(w, raw, err) {
		return
	}
	var s httpapi.MaintenanceSchedule
	if json.Unmarshal(raw, &s) != nil || !validSchedule(s) || (b.Action == "create" && (s.CaptainPersonId != *b.CaptainPersonId ||
		s.VehicleRevision != *b.VehicleRevision || string(s.Category) != string(*b.Category) || s.IntervalDays != *b.IntervalDays || s.NextDue != *b.NextDue || !s.Active || s.Revision != 1)) ||
		(b.Action != "create" && (s.Id != *b.ScheduleId || s.Revision != *b.Revision+1)) ||
		(b.Action == "complete" && (s.LastMaintenanceId == nil || *s.LastMaintenanceId != *b.MaintenanceId)) ||
		(b.Action == "pause" && s.Active) || (b.Action == "resume" && !s.Active) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, s)
}
