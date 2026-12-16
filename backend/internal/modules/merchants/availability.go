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

func storeAvailabilityFromRow(row merchantsqueries.GetOwnerAvailabilityRow) (httpapi.StoreAvailability, bool) {
	hours, ok := weeklyHoursFromJSON(row.WeeklyHours)
	if !ok || row.TimeZone != "Asia/Aden" {
		return httpapi.StoreAvailability{}, false
	}
	var closedDates []string
	if json.Unmarshal([]byte(row.ClosedDates), &closedDates) != nil || closedDates == nil || !validScheduleClosureDates(closedDates) {
		return httpapi.StoreAvailability{}, false
	}
	return httpapi.StoreAvailability{
		AcceptingOrders: row.AcceptingOrders,
		PauseReason:     row.PauseReason,
		PickupEnabled:   row.PickupEnabled,
		DeliveryEnabled: row.DeliveryEnabled,
		ScheduleEnabled: row.ScheduleEnabled,
		OpenNow:         row.OpenNow,
		TimeZone:        httpapi.StoreAvailabilityTimeZone(row.TimeZone),
		WeeklyHours:     hours,
		ClosedDates:     httpapi.StoreScheduleClosureDates(closedDates),
		Revision:        strconv.FormatInt(row.Revision, 10),
	}, true
}

func decodeSetStoreAvailability(body io.Reader) (httpapi.SetStoreAvailabilityInput, int64, bool) {
	var out httpapi.SetStoreAvailabilityInput
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(body, 8192,
		[]string{"acceptingOrders", "pauseReason", "pickupEnabled", "deliveryEnabled", "revision"},
		[]string{"scheduleEnabled", "weeklyHours", "closedDates"})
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
	return httpapi.SetStoreAvailabilityInput{
		AcceptingOrders: accepting,
		PauseReason:     reason,
		PickupEnabled:   pickup,
		DeliveryEnabled: delivery,
		Revision:        revStr,
		ScheduleEnabled: out.ScheduleEnabled,
		WeeklyHours:     out.WeeklyHours,
		ClosedDates:     out.ClosedDates,
	}, revision, true
}

func (a Merchants) GetStoreAvailability(w http.ResponseWriter, r *http.Request, id int64) {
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
	response, ok := storeAvailabilityFromRow(row)
	if !ok {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, response)
}

func (a Merchants) SetStoreAvailability(w http.ResponseWriter, r *http.Request, id int64) {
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
	next, err := a.queries.SetStoreAvailability(r.Context(), merchantsqueries.SetStoreAvailabilityParams{
		Subject:   subj,
		Target:    id,
		Expected:  expected,
		Accepting: input.AcceptingOrders,
		Reason:    input.PauseReason,
		Pickup:    input.PickupEnabled,
		Delivery:  input.DeliveryEnabled,
		ScheduleEnabled: scheduleEnabled,
		WeeklyHours:     weeklyHours,
		ClosedDates:     closedDates,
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
		response, ok := storeAvailabilityFromRow(row)
		if !ok {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, response)
	}
}
