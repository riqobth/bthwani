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

func validSafetyHoldText(value string) bool {
	if value == "" || utf8.RuneCountInString(value) > 500 {
		return false
	}
	for _, r := range value {
		if r < 0x20 || r == 0x7f {
			return false
		}
	}
	return true
}

func writeSafetyHoldList(w http.ResponseWriter, raw []byte, err error) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var holds []httpapi.VehicleSafetyHold
	if json.Unmarshal(raw, &holds) != nil || holds == nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, holds)
}

func writeSafetyHold(w http.ResponseWriter, raw []byte, err error) {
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
	var hold httpapi.VehicleSafetyHold
	if json.Unmarshal(raw, &hold) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, hold)
}

func (a Fulfillment) ListCaptainVehicleSafetyHolds(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.CaptainVehicleSafetyHolds(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	writeSafetyHoldList(w, raw, err)
}

func (a Fulfillment) ListOperatorVehicleSafetyHolds(w http.ResponseWriter, r *http.Request, params httpapi.ListOperatorVehicleSafetyHoldsParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	var captain pgtype.Int8
	if params.CaptainPersonId != nil {
		if !httpapi.ValidSafeID(*params.CaptainPersonId) {
			httpapi.WriteError(w, 400)
			return
		}
		captain = pgtype.Int8{Int64: *params.CaptainPersonId, Valid: true}
	}
	raw, err := a.queries.OperatorVehicleSafetyHolds(r.Context(), queries.OperatorVehicleSafetyHoldsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true},
		Captain: captain,
	})
	if err != nil {
		if httpapi.PGCode(err) == "22023" {
			httpapi.WriteError(w, 400)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 403)
		return
	}
	writeSafetyHoldList(w, raw, nil)
}

func (a Fulfillment) PlaceOperatorVehicleSafetyHold(w http.ResponseWriter, r *http.Request, personId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(personId) || r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.PlaceVehicleSafetyHoldInput
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	dec.DisallowUnknownFields()
	if dec.Decode(&body) != nil || dec.Decode(&struct{}{}) != io.EOF ||
		uuid.UUID(body.RequestId) == uuid.Nil || !httpapi.ValidSafeID(body.VehicleRevision) {
		httpapi.WriteError(w, 400)
		return
	}
	reason := strings.TrimSpace(body.Reason)
	conditions := strings.TrimSpace(body.ReturnConditions)
	if !validSafetyHoldText(reason) || !validSafetyHoldText(conditions) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PlaceVehicleSafetyHold(r.Context(), queries.PlaceVehicleSafetyHoldParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		RequestID:        pgtype.UUID{Bytes: [16]byte(body.RequestId), Valid: true},
		Captain:          personId,
		ExpectedRevision: body.VehicleRevision,
		Reason:           reason,
		ReturnConditions: conditions,
	})
	writeSafetyHold(w, raw, err)
}

func (a Fulfillment) ReleaseOperatorVehicleSafetyHold(w http.ResponseWriter, r *http.Request, holdId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(holdId) || r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.ReleaseVehicleSafetyHoldInput
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	dec.DisallowUnknownFields()
	if dec.Decode(&body) != nil || dec.Decode(&struct{}{}) != io.EOF ||
		uuid.UUID(body.RequestId) == uuid.Nil || !httpapi.ValidSafeID(body.VehicleRevision) {
		httpapi.WriteError(w, 400)
		return
	}
	note := strings.TrimSpace(body.ReleaseNote)
	if !validSafetyHoldText(note) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReleaseVehicleSafetyHold(r.Context(), queries.ReleaseVehicleSafetyHoldParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		RequestID:        pgtype.UUID{Bytes: [16]byte(body.RequestId), Valid: true},
		HoldID:           holdId,
		ExpectedRevision: body.VehicleRevision,
		ReleaseNote:      note,
	})
	writeSafetyHold(w, raw, err)
}
