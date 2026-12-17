package merchants

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"regexp"
	"sort"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var weeklyOpenTime = regexp.MustCompile(`^(?:[01][0-9]|2[0-3]):[0-5][0-9]$`)
var weeklyCloseTime = regexp.MustCompile(`^(?:[01][0-9]|2[0-3]):[0-5][0-9]$|^24:00$`)

type minuteRange struct{ start, end int }

func weeklyMinute(value string) int {
	h, _ := strconv.Atoi(value[:2])
	m, _ := strconv.Atoi(value[3:])
	return h*60 + m
}

func validWeeklyHours(hours httpapi.WeeklyHours) bool {
	if len(hours) != 7 {
		return false
	}
	segments := make([][]minuteRange, 7)
	for day, periods := range hours {
		if len(periods) > 8 {
			return false
		}
		for _, period := range periods {
			if !weeklyOpenTime.MatchString(period.OpensAt) || !weeklyCloseTime.MatchString(period.ClosesAt) {
				return false
			}
			start := weeklyMinute(period.OpensAt)
			end := weeklyMinute(period.ClosesAt)
			if period.ClosesAt == "24:00" {
				end = 1440
			}
			if start == end {
				return false
			}
			if start < end {
				segments[day] = append(segments[day], minuteRange{start, end})
			} else {
				segments[day] = append(segments[day], minuteRange{start, 1440})
				if end > 0 {
					segments[(day+1)%7] = append(segments[(day+1)%7], minuteRange{0, end})
				}
			}
		}
	}
	for _, day := range segments {
		sort.Slice(day, func(i, j int) bool { return day[i].start < day[j].start })
		for i := 1; i < len(day); i++ {
			if day[i-1].end > day[i].start {
				return false
			}
		}
	}
	return true
}

func decodeWeeklyHours(value any) (*httpapi.WeeklyHours, bool) {
	raw, err := json.Marshal(value)
	if err != nil {
		return nil, false
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	var hours httpapi.WeeklyHours
	if dec.Decode(&hours) != nil || !validWeeklyHours(hours) {
		return nil, false
	}
	return &hours, true
}

func weeklyHoursFromJSON(raw []byte) (httpapi.WeeklyHours, bool) {
	var hours httpapi.WeeklyHours
	if json.Unmarshal(raw, &hours) != nil || !validWeeklyHours(hours) {
		return nil, false
	}
	return hours, true
}

func validScheduleClosureDates(dates []string) bool {
	if len(dates) > 366 {
		return false
	}
	for i, value := range dates {
		parsed, err := time.Parse(time.DateOnly, value)
		if err != nil || parsed.Year() < 1 || parsed.Format(time.DateOnly) != value || (i > 0 && dates[i-1] >= value) {
			return false
		}
	}
	return true
}

func decodeScheduleClosureDates(value any) ([]string, bool) {
	entries, ok := value.([]any)
	if !ok || len(entries) > 366 {
		return nil, false
	}
	dates := make([]string, len(entries))
	for i, entry := range entries {
		date, ok := entry.(string)
		if !ok {
			return nil, false
		}
		dates[i] = date
	}
	sort.Strings(dates)
	if !validScheduleClosureDates(dates) {
		return nil, false
	}
	return dates, true
}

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
	return httpapi.StoreAvailability{
		AcceptingOrders:         row.AcceptingOrders,
		PauseReason:             row.PauseReason,
		PickupEnabled:           row.PickupEnabled,
		DeliveryEnabled:         row.DeliveryEnabled,
		ScheduleEnabled:         row.ScheduleEnabled,
		OpenNow:                 row.OpenNow,
		TimeZone:                httpapi.StoreAvailabilityTimeZone(row.TimeZone),
		WeeklyHours:             hours,
		ClosedDates:             httpapi.StoreScheduleClosureDates(closedDates),
		ServiceAreas:            serviceAreas,
		StoreDeliveryEnabled:    storeDelivery,
		PlatformDeliveryEnabled: platformDelivery,
		Revision:                strconv.FormatInt(row.Revision, 10),
	}, true
}

func decodeSetStoreAvailability(body io.Reader) (httpapi.SetStoreAvailabilityInput, int64, bool) {
	var out httpapi.SetStoreAvailabilityInput
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(body, 16384,
		[]string{"acceptingOrders", "pauseReason", "pickupEnabled", "deliveryEnabled", "revision"},
		[]string{"scheduleEnabled", "weeklyHours", "closedDates", "serviceAreaIds", "storeDeliveryEnabled", "platformDeliveryEnabled"})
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
	return httpapi.SetStoreAvailabilityInput{
		AcceptingOrders:         accepting,
		PauseReason:             reason,
		PickupEnabled:           pickup,
		DeliveryEnabled:         delivery,
		Revision:                revStr,
		ScheduleEnabled:         out.ScheduleEnabled,
		WeeklyHours:             out.WeeklyHours,
		ClosedDates:             out.ClosedDates,
		ServiceAreaIds:          out.ServiceAreaIds,
		StoreDeliveryEnabled:    out.StoreDeliveryEnabled,
		PlatformDeliveryEnabled: out.PlatformDeliveryEnabled,
	}, revision, true
}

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
	next, err := a.queries.SetStoreAvailability(r.Context(), merchantsqueries.SetStoreAvailabilityParams{
		Subject:                 subj,
		Target:                  id,
		Expected:                expected,
		Accepting:               input.AcceptingOrders,
		Reason:                  input.PauseReason,
		Pickup:                  input.PickupEnabled,
		Delivery:                input.DeliveryEnabled,
		ScheduleEnabled:         scheduleEnabled,
		WeeklyHours:             weeklyHours,
		ClosedDates:             closedDates,
		ServiceAreaIds:          serviceAreaIDs,
		StoreDeliveryEnabled:    storeDeliveryEnabled,
		PlatformDeliveryEnabled: platformDeliveryEnabled,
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
