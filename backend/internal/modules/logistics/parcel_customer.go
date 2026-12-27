package logistics

import (
	"encoding/json"
	"math"
	"net/http"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/logistics/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Logistics) ListCustomerParcels(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.ListCustomerParcels(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 403)
		return
	}
	var rows []httpapi.ParcelRequest
	if json.Unmarshal(raw, &rows) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, rows)
}

func (a Logistics) GetParcelSubmission(w http.ResponseWriter, r *http.Request, requestID uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if requestID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetParcelSubmission(r.Context(), queries.GetParcelSubmissionParams{
		Subject:   pgtype.UUID{Bytes: subject, Valid: true},
		RequestID: pgtype.UUID{Bytes: requestID, Valid: true},
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var receipt httpapi.ParcelRequest
	if json.Unmarshal(raw, &receipt) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, receipt)
}

func optionalAccessNote(raw *string) (pgtype.Text, bool) {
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

func validRequiredCoordPair(lat, lng float64) bool {
	if math.IsNaN(lat) || math.IsInf(lat, 0) || math.IsNaN(lng) || math.IsInf(lng, 0) ||
		lat < -90 || lat > 90 || lng < -180 || lng > 180 {
		return false
	}
	return true
}

func (a Logistics) CreateParcelRequest(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var body httpapi.CreateParcelRequestInput
	if !decodeParcelBodyWithRequiredPins(w, r, &body) {
		return
	}
	if !httpapi.ValidSafeID(body.PickupAreaId) || !httpapi.ValidSafeID(body.DropoffAreaId) ||
		strings.TrimSpace(body.PickupAddress) == "" || strings.TrimSpace(body.DropoffAddress) == "" ||
		strings.TrimSpace(body.RecipientName) == "" || strings.TrimSpace(body.ParcelDescription) == "" {
		httpapi.WriteError(w, 400)
		return
	}
	if !validRequiredCoordPair(body.PickupLatitude, body.PickupLongitude) ||
		!validRequiredCoordPair(body.DropoffLatitude, body.DropoffLongitude) {
		httpapi.WriteError(w, 400)
		return
	}
	var requestID pgtype.UUID
	if body.RequestId != nil {
		if *body.RequestId == uuid.Nil {
			httpapi.WriteError(w, 400)
			return
		}
		requestID = pgtype.UUID{Bytes: *body.RequestId, Valid: true}
	}
	var itemType pgtype.Text
	if body.ItemType != nil {
		if !body.ItemType.Valid() {
			httpapi.WriteError(w, 400)
			return
		}
		itemType = pgtype.Text{String: string(*body.ItemType), Valid: true}
	}
	var sizeClass pgtype.Text
	if body.SizeClass != nil {
		if !body.SizeClass.Valid() {
			httpapi.WriteError(w, 400)
			return
		}
		sizeClass = pgtype.Text{String: string(*body.SizeClass), Valid: true}
	}
	var weightGrams pgtype.Int4
	if body.WeightGrams != nil {
		if *body.WeightGrams < 1 || *body.WeightGrams > 500000 {
			httpapi.WriteError(w, 400)
			return
		}
		weightGrams = pgtype.Int4{Int32: int32(*body.WeightGrams), Valid: true}
	}
	fragile := body.Fragile != nil && *body.Fragile
	pickupNote, ok := optionalAccessNote(body.PickupAccessNote)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	dropoffNote, ok := optionalAccessNote(body.DropoffAccessNote)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CreateParcelRequest(r.Context(), queries.CreateParcelRequestParams{
		Subject:           pgtype.UUID{Bytes: subject, Valid: true},
		PickupAreaID:      body.PickupAreaId,
		PickupAddress:     strings.TrimSpace(body.PickupAddress),
		DropoffAreaID:     body.DropoffAreaId,
		DropoffAddress:    strings.TrimSpace(body.DropoffAddress),
		RecipientName:     strings.TrimSpace(body.RecipientName),
		ParcelDescription: strings.TrimSpace(body.ParcelDescription),
		RequestID:         requestID,
		ItemType:          itemType,
		SizeClass:         sizeClass,
		WeightGrams:       weightGrams,
		Fragile:           fragile,
		PickupAccessNote:  pickupNote,
		PickupLatitude:    body.PickupLatitude,
		PickupLongitude:   body.PickupLongitude,
		DropoffAccessNote: dropoffNote,
		DropoffLatitude:   body.DropoffLatitude,
		DropoffLongitude:  body.DropoffLongitude,
	})
	if err != nil {
		switch httpapi.PGCode(err) {
		case "22023":
			httpapi.WriteError(w, 400)
		case "23505":
			httpapi.WriteError(w, 409)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 403)
		return
	}
	var created httpapi.ParcelRequest
	if json.Unmarshal(raw, &created) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 201, created)
}

func (a Logistics) CancelCustomerParcel(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.CancelParcelInput
	if !decodeParcelBody(w, r, &body) {
		return
	}
	if body.Revision < 1 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CancelCustomerParcel(r.Context(), queries.CancelCustomerParcelParams{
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
	var updated httpapi.ParcelRequest
	if json.Unmarshal(raw, &updated) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, updated)
}

func (a Logistics) ListCustomerParcelHistory(w http.ResponseWriter, r *http.Request, params httpapi.ListCustomerParcelHistoryParams) {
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
	raw, err := a.queries.CustomerParcelHistory(r.Context(), queries.CustomerParcelHistoryParams{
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
	var page httpapi.ParcelHistoryPage
	if json.Unmarshal(raw, &page) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, page)
}
