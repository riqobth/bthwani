package mobility

import (
	"encoding/json"
	"math"
	"net/http"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/mobility/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Mobility) ListCustomerRides(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.ListCustomerRides(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 403)
		return
	}
	var rows []httpapi.Ride
	if json.Unmarshal(raw, &rows) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, rows)
}

func optionalRideAccessNote(raw *string) (pgtype.Text, bool) {
	if raw == nil {
		return pgtype.Text{}, true
	}
	trimmed := strings.TrimSpace(*raw)
	if trimmed == "" {
		return pgtype.Text{}, true
	}
	if len([]rune(trimmed)) > 160 || !httpapi.ValidTextField(trimmed, 160) {
		return pgtype.Text{}, false
	}
	return pgtype.Text{String: trimmed, Valid: true}, true
}

func optionalRideCoordPair(latRaw, lngRaw *float64) (pgtype.Float8, pgtype.Float8, bool) {
	if latRaw == nil && lngRaw == nil {
		return pgtype.Float8{}, pgtype.Float8{}, true
	}
	if latRaw == nil || lngRaw == nil {
		return pgtype.Float8{}, pgtype.Float8{}, false
	}
	lat, lng := *latRaw, *lngRaw
	if math.IsNaN(lat) || math.IsInf(lat, 0) || math.IsNaN(lng) || math.IsInf(lng, 0) ||
		lat < -90 || lat > 90 || lng < -180 || lng > 180 {
		return pgtype.Float8{}, pgtype.Float8{}, false
	}
	return pgtype.Float8{Float64: lat, Valid: true}, pgtype.Float8{Float64: lng, Valid: true}, true
}

func (a Mobility) RequestRide(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var body struct {
		httpapi.RequestRideInput
		IntermediateStop *struct {
			httpapi.RideIntermediateStop
			Latitude  *float64 `json:"latitude"`
			Longitude *float64 `json:"longitude"`
		} `json:"intermediateStop,omitempty"`
	}
	if !httpapi.DecodeJSONBody(r, 4<<10, &body) {
		httpapi.WriteError(w, 400)
		return
	}
	if !httpapi.ValidSafeID(body.PickupAreaId) || !httpapi.ValidSafeID(body.DropoffAreaId) ||
		!body.VehicleClass.Valid() || strings.TrimSpace(body.PickupAddress) == "" ||
		strings.TrimSpace(body.DropoffAddress) == "" {
		httpapi.WriteError(w, 400)
		return
	}
	if body.RequestId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	requestID := pgtype.UUID{Bytes: body.RequestId, Valid: true}
	pickupNote, ok := optionalRideAccessNote(body.PickupAccessNote)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	dropoffNote, ok := optionalRideAccessNote(body.DropoffAccessNote)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	pickupLat, pickupLng, ok := optionalRideCoordPair(body.PickupLatitude, body.PickupLongitude)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	dropoffLat, dropoffLng, ok := optionalRideCoordPair(body.DropoffLatitude, body.DropoffLongitude)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	var stopArea pgtype.Int8
	var stopAddress, stopNote pgtype.Text
	var stopLat, stopLng pgtype.Float8
	if body.IntermediateStop != nil {
		stop := body.IntermediateStop
		if !httpapi.ValidSafeID(stop.AreaId) || strings.TrimSpace(stop.Address) == "" || !httpapi.ValidTextField(strings.TrimSpace(stop.Address), 240) {
			httpapi.WriteError(w, 400)
			return
		}
		stopArea = pgtype.Int8{Int64: stop.AreaId, Valid: true}
		stopAddress = pgtype.Text{String: strings.TrimSpace(stop.Address), Valid: true}
		stopNote, ok = optionalRideAccessNote(stop.AccessNote)
		if !ok {
			httpapi.WriteError(w, 400)
			return
		}
		stopLat, stopLng, ok = optionalRideCoordPair(stop.Latitude, stop.Longitude)
		if !ok || !stopLat.Valid || !pickupLat.Valid || !dropoffLat.Valid {
			httpapi.WriteError(w, 400)
			return
		}
	}
	raw, err := a.queries.RequestRide(r.Context(), queries.RequestRideParams{
		Subject:                pgtype.UUID{Bytes: subject, Valid: true},
		PickupAreaID:           body.PickupAreaId,
		PickupAddress:          strings.TrimSpace(body.PickupAddress),
		DropoffAreaID:          body.DropoffAreaId,
		DropoffAddress:         strings.TrimSpace(body.DropoffAddress),
		VehicleClass:           string(body.VehicleClass),
		RequestID:              requestID,
		PickupAccessNote:       pickupNote,
		PickupLatitude:         pickupLat,
		PickupLongitude:        pickupLng,
		DropoffAccessNote:      dropoffNote,
		DropoffLatitude:        dropoffLat,
		DropoffLongitude:       dropoffLng,
		IntermediateAreaID:     stopArea,
		IntermediateAddress:    stopAddress,
		IntermediateAccessNote: stopNote,
		IntermediateLatitude:   stopLat,
		IntermediateLongitude:  stopLng,
	})
	if err != nil {
		if httpapi.PGCode(err) == "22023" {
			httpapi.WriteError(w, 400)
			return
		}
		if httpapi.PGCode(err) == "23505" {
			httpapi.WriteError(w, 409)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 403)
		return
	}
	var created httpapi.Ride
	if json.Unmarshal(raw, &created) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 201, created)
}

func (a Mobility) GetRideSubmission(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if requestID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetRideSubmission(r.Context(), queries.GetRideSubmissionParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestID: pgtype.UUID{Bytes: requestID, Valid: true},
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var receipt httpapi.Ride
	if json.Unmarshal(raw, &receipt) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, receipt)
}

func (a Mobility) CancelCustomerRide(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.CancelRideInput
	if !httpapi.DecodeJSONBody(r, 4<<10, &body) {
		httpapi.WriteError(w, 400)
		return
	}
	if body.Revision < 1 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CancelCustomerRide(r.Context(), queries.CancelCustomerRideParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		TargetID:         id,
		ExpectedRevision: body.Revision,
	})
	if err != nil {
		switch httpapi.PGCode(err) {
		case "40001":
			httpapi.WriteError(w, 409)
		case "22023":
			httpapi.WriteError(w, 400)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var updated httpapi.Ride
	if json.Unmarshal(raw, &updated) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, updated)
}

func (a Mobility) ListCaptainRides(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.CaptainListRides(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 403)
		return
	}
	var rows []httpapi.CaptainRide
	if json.Unmarshal(raw, &rows) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, rows)
}

func (a Mobility) TransitionCaptainRide(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.TransitionCaptainRideInput
	if !httpapi.DecodeJSONBody(r, 4<<10, &body) {
		httpapi.WriteError(w, 400)
		return
	}
	if body.Revision < 1 || !body.Action.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CaptainTransitionRide(r.Context(), queries.CaptainTransitionRideParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetID: id,
		ExpectedRevision: body.Revision, Action: string(body.Action),
	})
	if err != nil {
		switch httpapi.PGCode(err) {
		case "40001":
			httpapi.WriteError(w, 409)
		case "22023":
			httpapi.WriteError(w, 400)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var updated httpapi.CaptainAssignedRide
	if json.Unmarshal(raw, &updated) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, updated)
}

func (a Mobility) ListOperatorRides(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	raw, err := a.queries.OperatorListRides(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var rows []httpapi.Ride
	if json.Unmarshal(raw, &rows) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, rows)
}

func (a Mobility) ListCustomerRideHistory(w http.ResponseWriter, r *http.Request, params httpapi.ListCustomerRideHistoryParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidHistoryQuery(r, params.Before, params.Id) {
		httpapi.WriteError(w, 400)
		return
	}
	var before, id pgtype.Int8
	if params.Before != nil {
		before = pgtype.Int8{Int64: *params.Before, Valid: true}
	}
	if params.Id != nil {
		id = pgtype.Int8{Int64: *params.Id, Valid: true}
	}
	raw, err := a.queries.CustomerRideHistory(r.Context(), queries.CustomerRideHistoryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeID: before, ExactID: id,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 403)
		return
	}
	var page httpapi.RideHistoryPage
	if json.Unmarshal(raw, &page) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, page)
}
