package fulfillment

import (
	"encoding/json"
	"errors"
	"net/http"
	"strings"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func vehiclePgCode(err error) string {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		return pgErr.Code
	}
	return ""
}

func (a Fulfillment) GetCaptainVehicle(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.GetCaptainVehicle(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var vehicle httpapi.CaptainVehicle
	if json.Unmarshal(raw, &vehicle) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, vehicle)
}

func (a Fulfillment) UpsertCaptainVehicle(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.UpsertCaptainVehicleInput
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4<<10))
	dec.DisallowUnknownFields()
	if dec.Decode(&body) != nil || !body.VehicleType.Valid() || body.Revision < 0 {
		httpapi.WriteError(w, 400)
		return
	}
	plate := strings.TrimSpace(body.PlateNumber)
	model := strings.TrimSpace(body.MakeModel)
	color := strings.TrimSpace(body.Color)
	if plate == "" || model == "" || color == "" {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.UpsertCaptainVehicle(r.Context(), queries.UpsertCaptainVehicleParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		VehicleType:      string(body.VehicleType),
		PlateNumber:      plate,
		MakeModel:        model,
		Color:            color,
		ExpectedRevision: body.Revision,
	})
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
	var vehicle httpapi.CaptainVehicle
	if json.Unmarshal(raw, &vehicle) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, vehicle)
}

func (a Fulfillment) ListOperatorVehicles(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	raw, err := a.queries.OperatorListVehicles(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var rows []httpapi.OperatorCaptainVehicle
	if json.Unmarshal(raw, &rows) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, rows)
}

func (a Fulfillment) ReviewOperatorVehicle(w http.ResponseWriter, r *http.Request, personId int64) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	if !httpapi.ValidSafeID(personId) || r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.ReviewCaptainVehicleInput
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4<<10))
	dec.DisallowUnknownFields()
	if dec.Decode(&body) != nil || !body.State.Valid() || body.Revision < 1 {
		httpapi.WriteError(w, 400)
		return
	}
	note := strings.TrimSpace(body.Note)
	if body.State == httpapi.ReviewCaptainVehicleInputStateRejected && note == "" {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorReviewVehicle(r.Context(), queries.OperatorReviewVehicleParams{
		TargetCaptain:    personId,
		ExpectedRevision: body.Revision,
		NextState:        string(body.State),
		Note:             note,
	})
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
	var vehicle httpapi.OperatorCaptainVehicle
	if json.Unmarshal(raw, &vehicle) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, vehicle)
}
