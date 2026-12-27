package merchants

import (
	"encoding/json"
	"strconv"

	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func serviceAreasFromJSON(raw []byte) ([]httpapi.ActiveServiceArea, bool) {
	var areas []httpapi.ActiveServiceArea
	if json.Unmarshal(raw, &areas) != nil || areas == nil {
		return nil, false
	}
	for _, area := range areas {
		if !httpapi.ValidSafeID(area.CityId) || !httpapi.ValidSafeID(area.ServiceAreaId) ||
			len(area.CountryCode) != 2 || area.CountryCode[0] < 'A' || area.CountryCode[0] > 'Z' ||
			area.CountryCode[1] < 'A' || area.CountryCode[1] > 'Z' ||
			area.CityName == "" || !httpapi.ValidTextField(area.CityName, 100) ||
			area.ServiceAreaName == "" || !httpapi.ValidTextField(area.ServiceAreaName, 100) {
			return nil, false
		}
	}
	return areas, true
}

// Omit the additive projection unless the caller opted in. Keep an explicit
// empty array for callers that asked for it; absence means a legacy response.

func serviceAreasProjection(raw string, include *bool) (*[]httpapi.ActiveServiceArea, bool) {
	if include == nil || !*include {
		return nil, true
	}
	areas, ok := serviceAreasFromJSON([]byte(raw))
	if !ok {
		return nil, false
	}
	return &areas, true
}

func deliverySourcesProjection(storeEnabled, platformEnabled bool, include *bool) (*bool, *bool) {
	if include == nil || !*include {
		return nil, nil
	}
	return &storeEnabled, &platformEnabled
}

func storeAvailabilityFromRow(row merchantsqueries.GetOwnerAvailabilityRow, includeAreas, includeSources *bool) (httpapi.StoreAvailability, bool) {
	hours, ok := weeklyHoursFromJSON(row.WeeklyHours)
	if !ok || row.TimeZone != "Asia/Aden" {
		return httpapi.StoreAvailability{}, false
	}
	var closedDates []string
	if json.Unmarshal([]byte(row.ClosedDates), &closedDates) != nil || closedDates == nil || !validScheduleClosureDates(closedDates) {
		return httpapi.StoreAvailability{}, false
	}
	serviceAreas, ok := serviceAreasProjection(row.ServiceAreas, includeAreas)
	if !ok {
		return httpapi.StoreAvailability{}, false
	}
	storeDelivery, platformDelivery := deliverySourcesProjection(row.StoreDeliveryEnabled, row.PlatformDeliveryEnabled, includeSources)
	policy := httpapi.StoreAvailabilityOutsidePlatformHoursPolicy(row.OutsidePlatformHoursPolicy)
	if !policy.Valid() {
		return httpapi.StoreAvailability{}, false
	}
	var city *int
	if row.PlatformCityID.Valid {
		if !httpapi.ValidSafeID(row.PlatformCityID.Int64) {
			return httpapi.StoreAvailability{}, false
		}
		id := int(row.PlatformCityID.Int64)
		city = &id
	}
	return httpapi.StoreAvailability{
		AcceptingOrders:            row.AcceptingOrders,
		PauseReason:                row.PauseReason,
		PickupEnabled:              row.PickupEnabled,
		DeliveryEnabled:            row.DeliveryEnabled,
		ScheduleEnabled:            row.ScheduleEnabled,
		OpenNow:                    row.OpenNow,
		TimeZone:                   httpapi.StoreAvailabilityTimeZone(row.TimeZone),
		WeeklyHours:                hours,
		ClosedDates:                httpapi.StoreScheduleClosureDates(closedDates),
		ServiceAreas:               serviceAreas,
		StoreDeliveryEnabled:       storeDelivery,
		PlatformDeliveryEnabled:    platformDelivery,
		PlatformCityId:             city,
		OutsidePlatformHoursPolicy: policy,
		Revision:                   strconv.FormatInt(row.Revision, 10),
	}, true
}
