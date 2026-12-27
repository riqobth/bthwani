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

func (a Fulfillment) ListVehicleFuelReports(w http.ResponseWriter, r *http.Request, params httpapi.ListVehicleFuelReportsParams) {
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
	raw, err := a.queries.VehicleFuelPage(r.Context(), queries.VehicleFuelPageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeID: before})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" || string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	var reports []httpapi.VehicleFuelReport
	if json.Unmarshal(raw, &reports) != nil || reports == nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, reports)
}

func (a Fulfillment) RecordVehicleFuel(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	var body struct {
		httpapi.RecordVehicleFuelInput
		OdometerKm *int64 `json:"odometerKm"`
	}
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	dec.DisallowUnknownFields()
	if dec.Decode(&body) != nil || dec.Decode(&struct{}{}) != io.EOF || uuid.UUID(body.RequestId) == uuid.Nil ||
		!httpapi.ValidSafeID(body.CaptainPersonId) || !httpapi.ValidSafeID(body.VehicleRevision) || !body.FuelType.Valid() ||
		body.VolumeMl < 1 || body.VolumeMl > 1000000000 || body.OdometerKm == nil || *body.OdometerKm < 0 || *body.OdometerKm > 10000000 {
		httpapi.WriteError(w, 400)
		return
	}
	date, err := time.Parse("2006-01-02", body.FueledOn)
	ref := strings.TrimSpace(body.Reference)
	if err != nil || date.Year() < 1900 || utf8.RuneCountInString(ref) < 1 || utf8.RuneCountInString(ref) > 120 ||
		strings.IndexFunc(ref, unicode.IsControl) >= 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.RecordVehicleFuel(r.Context(), queries.RecordVehicleFuelParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestID: pgtype.UUID{Bytes: [16]byte(body.RequestId), Valid: true},
		Captain: body.CaptainPersonId, VehicleRevision: body.VehicleRevision, Fuel: string(body.FuelType),
		Volume: body.VolumeMl, Odometer: *body.OdometerKm, FueledOn: pgtype.Date{Time: date, Valid: true}, Reference: ref})
	if err != nil {
		switch httpapi.PGCode(err) {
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
	var report httpapi.VehicleFuelReport
	if json.Unmarshal(raw, &report) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, report)
}
