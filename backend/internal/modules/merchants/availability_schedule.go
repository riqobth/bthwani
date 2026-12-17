package merchants

import (
	"bytes"
	"encoding/json"
	"regexp"
	"sort"
	"strconv"
	"time"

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
