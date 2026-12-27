package geography

import (
	"encoding/json"
	"errors"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5"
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
	if !httpapi.ValidSafeID(cityId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.SetCityOperatingHoursInput
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16384)).Decode(&body); err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	if len(body.WeeklyHours) != 7 {
		httpapi.WriteError(w, 400)
		return
	}
	weeklyBytes, err := json.Marshal(body.WeeklyHours)
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	var expected pgtype.Int8
	if body.ExpectedRevision != nil {
		parsed, err := strconv.ParseInt(*body.ExpectedRevision, 10, 64)
		if err != nil || parsed < 1 {
			httpapi.WriteError(w, 400)
			return
		}
		expected = pgtype.Int8{Int64: parsed, Valid: true}
	}
	_, err = a.queries.ReadCityOperatingHours(r.Context(), cityId)
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	_, err = a.queries.UpsertCityOperatingHours(r.Context(), queries.UpsertCityOperatingHoursParams{
		CityID:           cityId,
		ScheduleEnabled:  body.ScheduleEnabled,
		WeeklyHours:      weeklyBytes,
		OperatorSubject:  pgtype.UUID{Bytes: subject, Valid: true},
		ExpectedRevision: expected,
	})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 409)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	updated, err := a.queries.ReadCityOperatingHours(r.Context(), cityId)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	item, err := toCityOperatingHours(updated.CityID, updated.CountryCode, updated.CityName, updated.ScheduleEnabled, updated.OpenNow, updated.WeeklyHours, updated.Revision)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, item)
}
