package logistics

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"math"
	"net/http"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/logistics/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeParcelBody(w http.ResponseWriter, r *http.Request, dst any) bool {
	data, ok := readParcelBody(w, r)
	if !ok {
		return false
	}
	return decodeParcelJSON(w, data, dst)
}

func decodeParcelBodyWithRequiredPins(w http.ResponseWriter, r *http.Request, dst any) bool {
	data, ok := readParcelBody(w, r)
	if !ok {
		return false
	}
	var fields map[string]json.RawMessage
	if json.Unmarshal(data, &fields) != nil {
		httpapi.WriteError(w, 400)
		return false
	}
	for _, field := range []string{"pickupLatitude", "pickupLongitude", "dropoffLatitude", "dropoffLongitude"} {
		value, present := fields[field]
		if !present || bytes.Equal(bytes.TrimSpace(value), []byte("null")) {
			httpapi.WriteError(w, 400)
			return false
		}
	}
	return decodeParcelJSON(w, data, dst)
}

func readParcelBody(w http.ResponseWriter, r *http.Request) ([]byte, bool) {
	if r.Body == nil {
		httpapi.WriteError(w, 400)
		return nil, false
	}
	data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, 8<<10))
	if err != nil {
		httpapi.WriteError(w, 400)
		return nil, false
	}
	return data, true
}

func decodeParcelJSON(w http.ResponseWriter, data []byte, dst any) bool {
	dec := json.NewDecoder(bytes.NewReader(data))
	dec.DisallowUnknownFields()
	if dec.Decode(dst) != nil {
		httpapi.WriteError(w, 400)
		return false
	}
	var trailing any
	if err := dec.Decode(&trailing); !errors.Is(err, io.EOF) {
		httpapi.WriteError(w, 400)
		return false
	}
	return true
}

func parcelPgCode(err error) string {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		return pgErr.Code
	}
	return ""
}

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
		switch parcelPgCode(err) {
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
		switch parcelPgCode(err) {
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

func (a Logistics) ListOperatorParcels(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	raw, err := a.queries.OperatorListParcels(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var rows []httpapi.ParcelRequest
	if json.Unmarshal(raw, &rows) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, rows)
}

func (a Logistics) UpdateOperatorParcel(w http.ResponseWriter, r *http.Request, id int64) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.UpdateOperatorParcelInput
	if !decodeParcelBody(w, r, &body) {
		return
	}
	if body.Revision < 1 || !body.Status.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	var qMinor pgtype.Int8
	if body.QuoteMinor != nil {
		if *body.QuoteMinor < 0 {
			httpapi.WriteError(w, 400)
			return
		}
		qMinor = pgtype.Int8{Int64: *body.QuoteMinor, Valid: true}
	}
	var qCurr pgtype.Text
	if body.QuoteCurrency != nil && strings.TrimSpace(*body.QuoteCurrency) != "" {
		qCurr = pgtype.Text{String: strings.ToUpper(strings.TrimSpace(*body.QuoteCurrency)), Valid: true}
	}
	if qMinor.Valid != qCurr.Valid || (body.Status == httpapi.UpdateOperatorParcelInputStatusQuoted && !qMinor.Valid) {
		httpapi.WriteError(w, 400)
		return
	}
	var expires pgtype.Timestamptz
	if body.QuoteExpiresAt != nil {
		if body.Status != httpapi.UpdateOperatorParcelInputStatusQuoted {
			httpapi.WriteError(w, 400)
			return
		}
		expires = pgtype.Timestamptz{Time: *body.QuoteExpiresAt, Valid: true}
	}
	raw, err := a.queries.OperatorUpdateParcel(r.Context(), queries.OperatorUpdateParcelParams{
		TargetID:         id,
		ExpectedRevision: body.Revision,
		NextStatus:       string(body.Status),
		QuoteMinor:       qMinor,
		QuoteCurrency:    qCurr,
		OperatorNote:     strings.TrimSpace(body.OperatorNote),
		QuoteExpiresAt:   expires,
	})
	if err != nil {
		switch parcelPgCode(err) {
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

func (a Logistics) ListCaptainParcels(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.CaptainListParcels(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 403)
		return
	}
	var rows []httpapi.CaptainParcel
	if json.Unmarshal(raw, &rows) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, rows)
}

func (a Logistics) TransitionCaptainParcel(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.TransitionCaptainParcelInput
	if !decodeParcelBody(w, r, &body) {
		return
	}
	if body.Revision < 1 || !body.Action.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	hasVehicle := body.VehicleId != nil || body.SelectionRevision != nil || body.IdentityRevision != nil
	var raw []byte
	var err error
	if hasVehicle {
		if body.VehicleId == nil || body.SelectionRevision == nil || body.IdentityRevision == nil ||
			!httpapi.ValidSafeID(*body.VehicleId) || !httpapi.ValidSafeID(*body.SelectionRevision) || !httpapi.ValidSafeID(*body.IdentityRevision) {
			httpapi.WriteError(w, 400)
			return
		}
		raw, err = a.queries.CaptainTransitionParcelWithVehicle(r.Context(), queries.CaptainTransitionParcelWithVehicleParams{
			Subject:           pgtype.UUID{Bytes: subject, Valid: true},
			TargetID:          id,
			ExpectedRevision:  body.Revision,
			Action:            string(body.Action),
			VehicleID:         pgtype.Int8{Int64: *body.VehicleId, Valid: true},
			SelectionRevision: pgtype.Int8{Int64: *body.SelectionRevision, Valid: true},
			IdentityRevision:  pgtype.Int8{Int64: *body.IdentityRevision, Valid: true},
		})
	} else {
		raw, err = a.queries.CaptainTransitionParcel(r.Context(), queries.CaptainTransitionParcelParams{
			Subject:          pgtype.UUID{Bytes: subject, Valid: true},
			TargetID:         id,
			ExpectedRevision: body.Revision,
			Action:           string(body.Action),
		})
	}
	if err != nil {
		switch parcelPgCode(err) {
		case "42501":
			httpapi.WriteError(w, 403)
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
	var updated httpapi.CaptainAssignedParcel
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
