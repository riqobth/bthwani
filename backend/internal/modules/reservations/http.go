package reservations

import (
	"encoding/json"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/reservations/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var reservationRevision = regexp.MustCompile(`^[1-9][0-9]{0,18}$`)
var reservationPhone = regexp.MustCompile(`^\+[1-9][0-9]{7,14}$`)
var reservationLocalStart = regexp.MustCompile(`^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}$`)

func reservationSubject(subject uuid.UUID) pgtype.UUID {
	return pgtype.UUID{Bytes: [16]byte(subject), Valid: true}
}

func reservationCommand(command uuid.UUID) pgtype.UUID {
	return pgtype.UUID{Bytes: [16]byte(command), Valid: command != uuid.Nil}
}

func validReservationRevision(value string) bool {
	if !reservationRevision.MatchString(value) {
		return false
	}
	parsed, err := strconv.ParseInt(value, 10, 64)
	return err == nil && parsed > 0
}

func writeReservationResult(w http.ResponseWriter, raw []byte, err error, successStatus int) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "", "null":
		httpapi.WriteError(w, 403)
	case "400":
		httpapi.WriteError(w, 400)
	case "404":
		httpapi.WriteError(w, 404)
	case "409":
		httpapi.WriteError(w, 409)
	default:
		if !json.Valid(raw) {
			httpapi.WriteError(w, 503)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(successStatus)
		_, _ = w.Write(raw)
	}
}

func decodeReservationBody(w http.ResponseWriter, r *http.Request, limit int, target any) bool {
	if !httpapi.DecodeJSONBody(r, limit, target) {
		httpapi.WriteError(w, 400)
		return false
	}
	return true
}

func marshalReservationBody(w http.ResponseWriter, body any) ([]byte, bool) {
	raw, err := json.Marshal(body)
	if err != nil {
		httpapi.WriteError(w, 400)
		return nil, false
	}
	return raw, true
}

func validUtcInterval(start, end time.Time) bool {
	return !start.IsZero() && !end.IsZero() && start.Location() == time.UTC && end.Location() == time.UTC &&
		start.Nanosecond() == 0 && end.Nanosecond() == 0 && start.Before(end)
}

func (a Reservations) ListPublicReservationOffers(w http.ResponseWriter, r *http.Request, params httpapi.ListPublicReservationOffersParams) {
	after := int64(0)
	if params.After != nil {
		after = int64(*params.After)
	}
	if after < 0 || after > 9007199254740991 || params.CategoryId != nil && !httpapi.ValidSafeID(*params.CategoryId) ||
		params.City != nil && (!httpapi.ValidTextField(*params.City, 100) || strings.TrimSpace(*params.City) == "") ||
		params.Currency != nil && !httpapi.ValidCurrencyCodeSyntax(*params.Currency) || params.Mode != nil && !params.Mode.Valid() ||
		params.Query != nil && (!httpapi.ValidTextField(*params.Query, 100) || strings.TrimSpace(*params.Query) == "") {
		httpapi.WriteError(w, 400)
		return
	}
	arg := queries.PublicOfferPageParams{AfterID: after}
	if params.CategoryId != nil {
		arg.CategoryID = pgtype.Int8{Int64: *params.CategoryId, Valid: true}
	}
	if params.City != nil {
		arg.City = pgtype.Text{String: *params.City, Valid: true}
	}
	if params.Mode != nil {
		arg.Mode = pgtype.Text{String: string(*params.Mode), Valid: true}
	}
	if params.Currency != nil {
		arg.Currency = pgtype.Text{String: *params.Currency, Valid: true}
	}
	if params.Query != nil {
		arg.Query = pgtype.Text{String: *params.Query, Valid: true}
	}
	raw, err := a.queries.PublicOfferPage(r.Context(), arg)
	if err != nil || !json.Valid(raw) {
		httpapi.WriteError(w, 503)
		return
	}
	var rows []json.RawMessage
	if json.Unmarshal(raw, &rows) != nil || len(rows) > 25 {
		httpapi.WriteError(w, 503)
		return
	}
	next := int64(0)
	if len(rows) == 25 {
		var last struct {
			ID int64 `json:"id"`
		}
		if json.Unmarshal(rows[23], &last) != nil {
			httpapi.WriteError(w, 503)
			return
		}
		next = last.ID
		rows = rows[:24]
	}
	items, err := json.Marshal(rows)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, struct {
		Items     json.RawMessage `json:"items"`
		NextAfter int64           `json:"nextAfter"`
	}{Items: items, NextAfter: next})
}

func (a Reservations) GetPublicReservationOffer(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublicOfferDetail(r.Context(), id)
	if err == nil && string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	writeReservationResult(w, raw, err, 200)
}

func (a Reservations) GetPublicReservationAvailability(w http.ResponseWriter, r *http.Request, id int64, params httpapi.GetPublicReservationAvailabilityParams) {
	if !httpapi.ValidSafeID(id) || !params.Mode.Valid() || params.Quantity < 1 || params.Quantity > 1000000 {
		httpapi.WriteError(w, 400)
		return
	}
	arg := queries.PublicOfferAvailabilityParams{OfferID: id, Mode: string(params.Mode), Quantity: int32(params.Quantity)}
	if params.Mode == httpapi.GetPublicReservationAvailabilityParamsModeDateRange {
		if params.StartDate == nil || params.EndDate == nil || params.StartLocal != nil {
			httpapi.WriteError(w, 400)
			return
		}
		arg.StartDate = pgtype.Text{String: params.StartDate.String(), Valid: true}
		arg.EndDate = pgtype.Text{String: params.EndDate.String(), Valid: true}
	} else {
		if params.StartLocal == nil || params.StartDate != nil || params.EndDate != nil ||
			!reservationLocalStart.MatchString(*params.StartLocal) {
			httpapi.WriteError(w, 400)
			return
		}
		arg.StartLocal = pgtype.Text{String: *params.StartLocal, Valid: true}
	}
	raw, err := a.queries.PublicOfferAvailability(r.Context(), arg)
	writeReservationResult(w, raw, err, 200)
}

func (a Reservations) ListCustomerReservations(w http.ResponseWriter, r *http.Request, params httpapi.ListCustomerReservationsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	after := int64(0)
	if params.After != nil {
		after = int64(*params.After)
	}
	if after < 0 || after > 9007199254740991 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CustomerReservationPage(r.Context(), queries.CustomerReservationPageParams{Subject: reservationSubject(subject), AfterID: after})
	writeReservationResult(w, raw, err, 200)
}

func (a Reservations) CreateCustomerReservation(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var body httpapi.CreateReservationInput
	if !decodeReservationBody(w, r, 16<<10, &body) {
		return
	}
	if uuid.UUID(body.RequestId) == uuid.Nil || !httpapi.ValidSafeID(body.OfferId) || !validReservationRevision(body.ExpectedOfferRevision) ||
		!body.Mode.Valid() || body.Quantity < 1 || body.Quantity > 1000000 || !httpapi.ValidTextField(body.ContactName, 100) ||
		body.ContactName == "" || !reservationPhone.MatchString(body.Phone) || body.ContactConsentVersion != "reservation-contact-v1" {
		httpapi.WriteError(w, 400)
		return
	}
	if body.Mode == httpapi.CreateReservationInputModeDateRange {
		if body.StartDate == nil || body.EndDate == nil || body.StartLocal != nil {
			httpapi.WriteError(w, 400)
			return
		}
	} else if body.StartLocal == nil || body.StartDate != nil || body.EndDate != nil {
		httpapi.WriteError(w, 400)
		return
	}
	rawBody, ok := marshalReservationBody(w, body)
	if !ok {
		return
	}
	raw, err := a.queries.CreateReservation(r.Context(), queries.CreateReservationParams{
		Subject: reservationSubject(subject), Command: reservationCommand(uuid.UUID(body.RequestId)), Body: rawBody,
	})
	writeReservationResult(w, raw, err, 201)
}

func (a Reservations) CancelCustomerReservation(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.CancelReservationInput
	if !decodeReservationBody(w, r, 4096, &body) {
		return
	}
	if uuid.UUID(body.RequestId) == uuid.Nil || !validReservationRevision(body.ExpectedRevision) {
		httpapi.WriteError(w, 400)
		return
	}
	rawBody, ok := marshalReservationBody(w, body)
	if !ok {
		return
	}
	raw, err := a.queries.CancelCustomerReservation(r.Context(), queries.CancelCustomerReservationParams{
		Subject: reservationSubject(subject), ReservationID: id, Command: reservationCommand(uuid.UUID(body.RequestId)), Body: rawBody,
	})
	writeReservationResult(w, raw, err, 200)
}

func (a Reservations) GetMerchantReservations(w http.ResponseWriter, r *http.Request, storeId int64, params httpapi.GetMerchantReservationsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	after := int64(0)
	if params.After != nil {
		after = int64(*params.After)
	}
	if !httpapi.ValidSafeID(storeId) || after < 0 || after > 9007199254740991 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreWorkspace(r.Context(), queries.StoreWorkspaceParams{Subject: reservationSubject(subject), StoreID: storeId, AfterID: after})
	writeReservationResult(w, raw, err, 200)
}

func (a Reservations) CreateMerchantReservationBlock(w http.ResponseWriter, r *http.Request, storeId int64, offerId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var body httpapi.CreateReservationBlockInput
	if !httpapi.ValidSafeID(storeId) || !httpapi.ValidSafeID(offerId) || !decodeReservationBody(w, r, 4096, &body) {
		if !httpapi.ValidSafeID(storeId) || !httpapi.ValidSafeID(offerId) {
			httpapi.WriteError(w, 400)
		}
		return
	}
	if uuid.UUID(body.RequestId) == uuid.Nil || !validReservationRevision(body.ExpectedAvailabilityRevision) ||
		body.Quantity < 1 || body.Quantity > 1000000 || !validUtcInterval(body.StartsAtUtc, body.EndsAtUtc) {
		httpapi.WriteError(w, 400)
		return
	}
	rawBody, ok := marshalReservationBody(w, body)
	if !ok {
		return
	}
	raw, err := a.queries.CreateBlock(r.Context(), queries.CreateBlockParams{Subject: reservationSubject(subject), StoreID: storeId,
		OfferID: offerId, Command: reservationCommand(uuid.UUID(body.RequestId)), Body: rawBody})
	writeReservationResult(w, raw, err, 201)
}

func (a Reservations) RemoveMerchantReservationBlock(w http.ResponseWriter, r *http.Request, storeId int64, offerId int64, blockId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(storeId) || !httpapi.ValidSafeID(offerId) || !httpapi.ValidSafeID(blockId) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.RemoveReservationBlockInput
	if !decodeReservationBody(w, r, 4096, &body) {
		return
	}
	if uuid.UUID(body.RequestId) == uuid.Nil || !validReservationRevision(body.ExpectedRevision) || !validReservationRevision(body.ExpectedAvailabilityRevision) {
		httpapi.WriteError(w, 400)
		return
	}
	rawBody, ok := marshalReservationBody(w, body)
	if !ok {
		return
	}
	raw, err := a.queries.RemoveBlock(r.Context(), queries.RemoveBlockParams{Subject: reservationSubject(subject), StoreID: storeId,
		OfferID: offerId, BlockID: blockId, Command: reservationCommand(uuid.UUID(body.RequestId)), Body: rawBody})
	writeReservationResult(w, raw, err, 200)
}

func (a Reservations) CreateMerchantReservationOffer(w http.ResponseWriter, r *http.Request, storeId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var body httpapi.CreateReservationOfferInput
	if !httpapi.ValidSafeID(storeId) || !decodeReservationBody(w, r, 16<<10, &body) {
		if !httpapi.ValidSafeID(storeId) {
			httpapi.WriteError(w, 400)
		}
		return
	}
	if uuid.UUID(body.RequestId) == uuid.Nil || !httpapi.ValidTextField(body.Title, 120) || body.Title == "" ||
		!httpapi.ValidTextField(body.Description, 5000) || !httpapi.ValidTextField(body.Terms, 5000) || body.Terms == "" ||
		!httpapi.ValidSafeID(body.CategoryId) || !body.Mode.Valid() || !body.PriceUnit.Valid() || body.UnitPriceMinor < 0 ||
		!httpapi.ValidCurrencyCodeSyntax(body.Currency) || !body.State.Valid() || body.Capacity < 1 || body.Capacity > 1000000 {
		httpapi.WriteError(w, 400)
		return
	}
	if body.Mode == httpapi.CreateReservationOfferInputModeDateRange {
		if body.AppointmentDurationMinutes != nil || body.PriceUnit != httpapi.CreateReservationOfferInputPriceUnitDay {
			httpapi.WriteError(w, 400)
			return
		}
	} else if body.AppointmentDurationMinutes == nil || *body.AppointmentDurationMinutes < 1 || *body.AppointmentDurationMinutes > 1440 ||
		(body.PriceUnit == httpapi.CreateReservationOfferInputPriceUnitHour && *body.AppointmentDurationMinutes%60 != 0) ||
		(body.PriceUnit != httpapi.CreateReservationOfferInputPriceUnitHour && body.PriceUnit != httpapi.CreateReservationOfferInputPriceUnitBooking) {
		httpapi.WriteError(w, 400)
		return
	}
	rawBody, ok := marshalReservationBody(w, body)
	if !ok {
		return
	}
	raw, err := a.queries.CreateOffer(r.Context(), queries.CreateOfferParams{Subject: reservationSubject(subject), StoreID: storeId,
		Command: reservationCommand(uuid.UUID(body.RequestId)), Body: rawBody})
	writeReservationResult(w, raw, err, 201)
}

func (a Reservations) UpdateMerchantReservationOffer(w http.ResponseWriter, r *http.Request, storeId int64, offerId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var body httpapi.UpdateReservationOfferInput
	if !httpapi.ValidSafeID(storeId) || !httpapi.ValidSafeID(offerId) || !decodeReservationBody(w, r, 16<<10, &body) {
		if !httpapi.ValidSafeID(storeId) || !httpapi.ValidSafeID(offerId) {
			httpapi.WriteError(w, 400)
		}
		return
	}
	if uuid.UUID(body.RequestId) == uuid.Nil || !validReservationRevision(body.ExpectedRevision) || !httpapi.ValidTextField(body.Title, 120) || body.Title == "" ||
		!httpapi.ValidTextField(body.Description, 5000) || !httpapi.ValidTextField(body.Terms, 5000) || body.Terms == "" ||
		!httpapi.ValidSafeID(body.CategoryId) || !body.Mode.Valid() || !body.PriceUnit.Valid() || body.UnitPriceMinor < 0 ||
		body.Capacity < 1 || body.Capacity > 1000000 ||
		!httpapi.ValidCurrencyCodeSyntax(body.Currency) || !body.State.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	if body.Mode == httpapi.UpdateReservationOfferInputModeDateRange {
		if body.AppointmentDurationMinutes != nil || body.PriceUnit != httpapi.UpdateReservationOfferInputPriceUnitDay {
			httpapi.WriteError(w, 400)
			return
		}
	} else if body.AppointmentDurationMinutes == nil || *body.AppointmentDurationMinutes < 1 || *body.AppointmentDurationMinutes > 1440 ||
		(body.PriceUnit == httpapi.UpdateReservationOfferInputPriceUnitHour && *body.AppointmentDurationMinutes%60 != 0) ||
		(body.PriceUnit != httpapi.UpdateReservationOfferInputPriceUnitHour && body.PriceUnit != httpapi.UpdateReservationOfferInputPriceUnitBooking) {
		httpapi.WriteError(w, 400)
		return
	}
	rawBody, ok := marshalReservationBody(w, body)
	if !ok {
		return
	}
	raw, err := a.queries.UpdateOffer(r.Context(), queries.UpdateOfferParams{Subject: reservationSubject(subject), StoreID: storeId,
		OfferID: offerId, Command: reservationCommand(uuid.UUID(body.RequestId)), Body: rawBody})
	writeReservationResult(w, raw, err, 200)
}

func (a Reservations) DecideMerchantReservation(w http.ResponseWriter, r *http.Request, storeId int64, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(storeId) || !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.ReservationTransitionInput
	if !decodeReservationBody(w, r, 4096, &body) {
		return
	}
	if uuid.UUID(body.RequestId) == uuid.Nil || !validReservationRevision(body.ExpectedRevision) || !body.Action.Valid() ||
		!httpapi.ValidTextField(body.Reason, 500) || (body.Action == httpapi.ReservationTransitionInputActionDecline && body.Reason == "") {
		httpapi.WriteError(w, 400)
		return
	}
	rawBody, ok := marshalReservationBody(w, body)
	if !ok {
		return
	}
	raw, err := a.queries.DecideStoreReservation(r.Context(), queries.DecideStoreReservationParams{Subject: reservationSubject(subject), StoreID: storeId,
		ReservationID: id, Command: reservationCommand(uuid.UUID(body.RequestId)), Body: rawBody})
	writeReservationResult(w, raw, err, 200)
}
