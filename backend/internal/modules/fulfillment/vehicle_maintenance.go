package fulfillment

import (
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Fulfillment) ListVehicleMaintenance(w http.ResponseWriter, r *http.Request, params httpapi.ListVehicleMaintenanceParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !validInspectionCursor(params.Before) {
		httpapi.WriteError(w, 400)
		return
	}
	var before pgtype.Int8
	if params.Before != nil {
		before = pgtype.Int8{Int64: *params.Before, Valid: true}
	}
	raw, err := a.queries.VehicleMaintenancePage(r.Context(), queries.VehicleMaintenancePageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeID: before})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" || string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	var records []httpapi.VehicleMaintenanceRecord
	if json.Unmarshal(raw, &records) != nil || records == nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, records)
}

func (a Fulfillment) RecordVehicleMaintenance(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.RecordVehicleMaintenanceInput
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	dec.DisallowUnknownFields()
	if dec.Decode(&body) != nil || dec.Decode(&struct{}{}) != io.EOF ||
		uuid.UUID(body.RequestId) == uuid.Nil || !httpapi.ValidSafeID(body.CaptainPersonId) ||
		!httpapi.ValidSafeID(body.VehicleRevision) || !body.Category.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	date, err := time.Parse("2006-01-02", body.CompletedOn)
	notes := strings.TrimSpace(body.Notes)
	if err != nil || date.Year() < 1900 || utf8.RuneCountInString(notes) < 1 || utf8.RuneCountInString(notes) > 500 ||
		strings.IndexFunc(notes, unicode.IsControl) >= 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.RecordVehicleMaintenance(r.Context(), queries.RecordVehicleMaintenanceParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestID: pgtype.UUID{Bytes: [16]byte(body.RequestId), Valid: true},
		Captain: body.CaptainPersonId, VehicleRevision: body.VehicleRevision, Category: string(body.Category),
		CompletedOn: pgtype.Date{Time: date, Valid: true}, Notes: notes})
	if err != nil {
		switch vehiclePgCode(err) {
		case "22023":
			httpapi.WriteError(w, 400)
		case "40001":
			httpapi.WriteError(w, 409)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var record httpapi.VehicleMaintenanceRecord
	if json.Unmarshal(raw, &record) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, record)
}
