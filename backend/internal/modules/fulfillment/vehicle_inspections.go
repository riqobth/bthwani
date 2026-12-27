package fulfillment

import (
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func writeInspectionReports(w http.ResponseWriter, raw []byte, err error) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var reports []httpapi.VehicleInspectionReport
	if json.Unmarshal(raw, &reports) != nil || reports == nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, reports)
}

func validInspectionCursor(before *int64) bool {
	return before == nil || (*before > 0 && *before <= 9007199254740991)
}

func (a Fulfillment) ListCaptainVehicleInspections(w http.ResponseWriter, r *http.Request, params httpapi.ListCaptainVehicleInspectionsParams) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if !validInspectionCursor(params.Before) {
		httpapi.WriteError(w, 400)
		return
	}
	if params.Before != nil {
		raw, err := a.queries.CaptainVehicleInspectionsBefore(r.Context(), queries.CaptainVehicleInspectionsBeforeParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeID: *params.Before,
		})
		writeInspectionReports(w, raw, err)
		return
	}
	raw, err := a.queries.CaptainVehicleInspections(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	writeInspectionReports(w, raw, err)
}

func (a Fulfillment) ListOperatorVehicleInspections(w http.ResponseWriter, r *http.Request, params httpapi.ListOperatorVehicleInspectionsParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !validInspectionCursor(params.Before) {
		httpapi.WriteError(w, 400)
		return
	}
	if params.Before != nil {
		raw, err := a.queries.OperatorVehicleInspectionsBefore(r.Context(), queries.OperatorVehicleInspectionsBeforeParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeID: *params.Before,
		})
		writeInspectionReports(w, raw, err)
		return
	}
	raw, err := a.queries.OperatorVehicleInspections(r.Context())
	writeInspectionReports(w, raw, err)
}

func (a Fulfillment) SubmitCaptainVehicleInspection(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.SubmitVehicleInspectionInput
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	dec.DisallowUnknownFields()
	if dec.Decode(&body) != nil || dec.Decode(&struct{}{}) != io.EOF ||
		uuid.UUID(body.RequestId) == uuid.Nil || !httpapi.ValidSafeID(body.VehicleRevision) ||
		!body.Findings.Valid() || utf8.RuneCountInString(body.Notes) > 500 {
		httpapi.WriteError(w, 400)
		return
	}
	notes := strings.TrimSpace(body.Notes)
	if body.Findings == httpapi.VehicleInspectionFindingsReported && notes == "" {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SubmitVehicleInspection(r.Context(), queries.SubmitVehicleInspectionParams{
		Subject:         pgtype.UUID{Bytes: subject, Valid: true},
		RequestID:       pgtype.UUID{Bytes: [16]byte(body.RequestId), Valid: true},
		VehicleRevision: body.VehicleRevision, Findings: string(body.Findings), Notes: notes,
	})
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
	var report httpapi.VehicleInspectionReport
	if json.Unmarshal(raw, &report) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, report)
}
