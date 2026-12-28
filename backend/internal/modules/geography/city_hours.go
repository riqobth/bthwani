package geography

import (
	"context"
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/geography/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func toCityOperatingHours(cityID int64, countryCode, cityName string, scheduleEnabled, openNow bool, rawWeekly []byte, revision int64) (httpapi.CityOperatingHours, error) {
	var weekly httpapi.WeeklyHours
	if err := json.Unmarshal(rawWeekly, &weekly); err != nil {
		return httpapi.CityOperatingHours{}, err
	}
	return httpapi.CityOperatingHours{
		CityId:          cityID,
		CountryCode:     countryCode,
		CityName:        cityName,
		ScheduleEnabled: scheduleEnabled,
		OpenNow:         openNow,
		TimeZone:        httpapi.CityOperatingHoursTimeZoneAsiaAden,
		WeeklyHours:     weekly,
		Revision:        strconv.FormatInt(revision, 10),
	}, nil
}

// ListCityOperatingHours returns public platform operating hours for all active cities.
func (a Geography) ListCityOperatingHours(w http.ResponseWriter, r *http.Request) {
	rows, err := a.queries.ListCityOperatingHours(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.CityOperatingHours, 0, len(rows))
	for _, row := range rows {
		item, err := toCityOperatingHours(row.CityID, row.CountryCode, row.CityName, row.ScheduleEnabled, row.OpenNow, row.WeeklyHours, row.Revision)
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		out = append(out, item)
	}
	httpapi.WriteJSON(w, 200, out)
}

// SetCityOperatingHours updates a city's platform operating hours under operator authorization.
func (a Geography) SetCityOperatingHours(w http.ResponseWriter, r *http.Request, cityId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	var body struct {
		ScheduleEnabled  *bool               `json:"scheduleEnabled"`
		WeeklyHours      httpapi.WeeklyHours `json:"weeklyHours"`
		ExpectedRevision json.RawMessage     `json:"expectedRevision"`
	}
	if !httpapi.ValidSafeID(cityId) || !httpapi.DecodeJSONBody(r, 16384, &body) ||
		body.ScheduleEnabled == nil || len(body.WeeklyHours) != 7 {
		httpapi.WriteError(w, 400)
		return
	}
	var expected pgtype.Int8
	if body.ExpectedRevision != nil {
		var revision string
		if json.Unmarshal(body.ExpectedRevision, &revision) != nil {
			httpapi.WriteError(w, 400)
			return
		}
		parsed, valid := parseRevision(revision)
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		expected = pgtype.Int8{Int64: parsed, Valid: true}
	}
	weeklyBytes, err := json.Marshal(body.WeeklyHours)
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	mutateGeography(a, w, r, func(ctx context.Context, q *queries.Queries) (httpapi.CityOperatingHours, int64, error) {
		revision, err := q.SetCityOperatingHours(ctx, queries.SetCityOperatingHoursParams{
			OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true},
			CityID:          cityId, ScheduleEnabled: *body.ScheduleEnabled, WeeklyHours: weeklyBytes,
			ExpectedRevision: expected,
		})
		if err != nil || revision <= 0 {
			return httpapi.CityOperatingHours{}, revision, err
		}
		row, err := q.ReadCityOperatingHours(ctx, cityId)
		if err != nil {
			return httpapi.CityOperatingHours{}, revision, err
		}
		result, err := toCityOperatingHours(row.CityID, row.CountryCode, row.CityName, row.ScheduleEnabled, row.OpenNow, row.WeeklyHours, row.Revision)
		return result, revision, err
	})
}
