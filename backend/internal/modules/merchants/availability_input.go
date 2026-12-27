package merchants

import (
	"io"
	"math"
	"sort"
	"strconv"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeServiceAreaIDs(value any) ([]int64, bool) {
	entries, ok := value.([]any)
	if !ok || len(entries) > 200 {
		return nil, false
	}
	seen := make(map[int64]struct{}, len(entries))
	ids := make([]int64, 0, len(entries))
	for _, entry := range entries {
		id, ok := httpapi.ParseStrictInt64(entry, 1, 9007199254740991)
		if !ok {
			return nil, false
		}
		if _, dup := seen[id]; dup {
			return nil, false
		}
		seen[id] = struct{}{}
		ids = append(ids, id)
	}
	sort.Slice(ids, func(i, j int) bool { return ids[i] < ids[j] })
	return ids, true
}

func decodeSetStoreAvailability(body io.Reader) (httpapi.SetStoreAvailabilityInput, int64, bool) {
	var out httpapi.SetStoreAvailabilityInput
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(body, 16384,
		[]string{"acceptingOrders", "pauseReason", "pickupEnabled", "deliveryEnabled", "revision"},
		[]string{"scheduleEnabled", "weeklyHours", "closedDates", "serviceAreaIds", "storeDeliveryEnabled", "platformDeliveryEnabled", "platformCityId", "outsidePlatformHoursPolicy"})
	if !ok {
		return out, 0, false
	}
	accepting, okA := fields["acceptingOrders"].(bool)
	reason, okP := fields["pauseReason"].(string)
	pickup, okPick := fields["pickupEnabled"].(bool)
	delivery, okDel := fields["deliveryEnabled"].(bool)
	revStr, okR := fields["revision"].(string)
	weeklyRaw, hasHours := fields["weeklyHours"]
	scheduleValue, hasSchedule := fields["scheduleEnabled"]
	closedDatesRaw, hasClosedDates := fields["closedDates"]
	serviceAreaIDsRaw, hasServiceAreaIDs := fields["serviceAreaIds"]
	revision, err := strconv.ParseInt(revStr, 10, 64)
	if !okA || !okP || !okPick || !okDel || !okR || err != nil || revision < 1 ||
		strconv.FormatInt(revision, 10) != revStr || (!pickup && !delivery) ||
		!httpapi.ValidTextField(reason, 200) || (accepting && reason != "") || hasHours != hasSchedule {
		return out, 0, false
	}
	if hasHours {
		enabled, ok := scheduleValue.(bool)
		weekly, valid := decodeWeeklyHours(weeklyRaw)
		if !ok || !valid {
			return out, 0, false
		}
		out.ScheduleEnabled = &enabled
		out.WeeklyHours = weekly
	}
	if hasClosedDates {
		closedDates, valid := decodeScheduleClosureDates(closedDatesRaw)
		if !valid {
			return out, 0, false
		}
		typedDates := httpapi.StoreScheduleClosureDates(closedDates)
		out.ClosedDates = &typedDates
	}
	if hasServiceAreaIDs {
		areaIDs, valid := decodeServiceAreaIDs(serviceAreaIDsRaw)
		if !valid {
			return out, 0, false
		}
		typedIDs := httpapi.ServiceAreaIdList(areaIDs)
		out.ServiceAreaIds = &typedIDs
	}
	if storeDelRaw, hasStoreDel := fields["storeDeliveryEnabled"]; hasStoreDel {
		v, ok := storeDelRaw.(bool)
		if !ok {
			return out, 0, false
		}
		out.StoreDeliveryEnabled = &v
	}
	if platDelRaw, hasPlatDel := fields["platformDeliveryEnabled"]; hasPlatDel {
		v, ok := platDelRaw.(bool)
		if !ok {
			return out, 0, false
		}
		out.PlatformDeliveryEnabled = &v
	}
	if delivery && out.StoreDeliveryEnabled != nil && !*out.StoreDeliveryEnabled &&
		out.PlatformDeliveryEnabled != nil && !*out.PlatformDeliveryEnabled {
		return out, 0, false
	}
	if raw, found := fields["platformCityId"]; found {
		id, valid := httpapi.ParseStrictInt64(raw, 1, math.MaxInt32)
		if !valid || id < 1 || id > math.MaxInt32 {
			return out, 0, false
		}
		city := int(id)
		out.PlatformCityId = &city
	}
	if raw, found := fields["outsidePlatformHoursPolicy"]; found {
		value, ok := raw.(string)
		policy := httpapi.SetStoreAvailabilityInputOutsidePlatformHoursPolicy(value)
		if !ok || !policy.Valid() {
			return out, 0, false
		}
		out.OutsidePlatformHoursPolicy = &policy
	}
	return httpapi.SetStoreAvailabilityInput{
		AcceptingOrders:            accepting,
		PauseReason:                reason,
		PickupEnabled:              pickup,
		DeliveryEnabled:            delivery,
		Revision:                   revStr,
		ScheduleEnabled:            out.ScheduleEnabled,
		WeeklyHours:                out.WeeklyHours,
		ClosedDates:                out.ClosedDates,
		ServiceAreaIds:             out.ServiceAreaIds,
		StoreDeliveryEnabled:       out.StoreDeliveryEnabled,
		PlatformDeliveryEnabled:    out.PlatformDeliveryEnabled,
		PlatformCityId:             out.PlatformCityId,
		OutsidePlatformHoursPolicy: out.OutsidePlatformHoursPolicy,
	}, revision, true
}
