package merchants

import (
	"encoding/json"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Merchants) GetStoreAvailability(w http.ResponseWriter, r *http.Request, id int64, params httpapi.GetStoreAvailabilityParams) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	if _, linked := a.requireLinkedPersonID(w, r, subject); !linked {
		return
	}
	row, err := a.queries.GetOwnerAvailability(r.Context(), merchantsqueries.GetOwnerAvailabilityParams{
		ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true},
		StoreID:         id,
	})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	response, ok := storeAvailabilityFromRow(row, params.IncludeServiceAreas, params.IncludeDeliverySources)
	if !ok {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, response)
}

func (a Merchants) SetStoreAvailability(w http.ResponseWriter, r *http.Request, id int64, params httpapi.SetStoreAvailabilityParams) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, expected, ok := decodeSetStoreAvailability(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	if _, linked := a.requireLinkedPersonID(w, r, subject); !linked {
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	scheduleEnabled := pgtype.Bool{}
	var weeklyHours []byte
	var closedDates []byte
	if input.ScheduleEnabled != nil {
		scheduleEnabled = pgtype.Bool{Bool: *input.ScheduleEnabled, Valid: true}
		var err error
		weeklyHours, err = json.Marshal(input.WeeklyHours)
		if err != nil {
			httpapi.WriteError(w, 400)
			return
		}
	}
	if input.ClosedDates != nil {
		var err error
		closedDates, err = json.Marshal(input.ClosedDates)
		if err != nil {
			httpapi.WriteError(w, 400)
			return
		}
	}
	var serviceAreaIDs []int64
	if input.ServiceAreaIds != nil {
		if *input.ServiceAreaIds == nil {
			serviceAreaIDs = []int64{}
		} else {
			serviceAreaIDs = *input.ServiceAreaIds
		}
	}
	var storeDeliveryEnabled, platformDeliveryEnabled pgtype.Bool
	if input.StoreDeliveryEnabled != nil {
		storeDeliveryEnabled = pgtype.Bool{Bool: *input.StoreDeliveryEnabled, Valid: true}
	}
	if input.PlatformDeliveryEnabled != nil {
		platformDeliveryEnabled = pgtype.Bool{Bool: *input.PlatformDeliveryEnabled, Valid: true}
	}
	var city pgtype.Int8
	var policy pgtype.Text
	if input.PlatformCityId != nil {
		city = pgtype.Int8{Int64: int64(*input.PlatformCityId), Valid: true}
	}
	if input.OutsidePlatformHoursPolicy != nil {
		policy = pgtype.Text{String: string(*input.OutsidePlatformHoursPolicy), Valid: true}
	}
	next, err := a.queries.SetStoreAvailability(r.Context(), merchantsqueries.SetStoreAvailabilityParams{
		Subject:                    subj,
		Target:                     id,
		Expected:                   expected,
		Accepting:                  input.AcceptingOrders,
		Reason:                     input.PauseReason,
		Pickup:                     input.PickupEnabled,
		Delivery:                   input.DeliveryEnabled,
		ScheduleEnabled:            scheduleEnabled,
		WeeklyHours:                weeklyHours,
		ClosedDates:                closedDates,
		ServiceAreaIds:             serviceAreaIDs,
		StoreDeliveryEnabled:       storeDeliveryEnabled,
		PlatformDeliveryEnabled:    platformDeliveryEnabled,
		PlatformCityID:             city,
		OutsidePlatformHoursPolicy: policy,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == -3:
		httpapi.WriteError(w, 400)
	case next == -2:
		httpapi.WriteError(w, 403)
	case next == 0:
		httpapi.WriteError(w, 404)
	case next < 0:
		httpapi.WriteError(w, 409)
	default:
		row, err := a.queries.GetOwnerAvailability(r.Context(), merchantsqueries.GetOwnerAvailabilityParams{
			ProviderSubject: subj,
			StoreID:         id,
		})
		if errors.Is(err, pgx.ErrNoRows) {
			httpapi.WriteError(w, 404)
			return
		}
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		response, ok := storeAvailabilityFromRow(row, params.IncludeServiceAreas, params.IncludeDeliverySources)
		if !ok {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, response)
	}
}
