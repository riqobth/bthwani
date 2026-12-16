package geography

import (
	"net/http"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/geography/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Geography) ListActiveServiceAreas(w http.ResponseWriter, r *http.Request) {
	rows, err := a.queries.ListActiveServiceAreas(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.ActiveServiceArea, 0, len(rows))
	for _, v := range rows {
		out = append(out, httpapi.ActiveServiceArea{CityId: v.CityID, CountryCode: v.CountryCode, CityName: v.CityName, ServiceAreaId: v.ServiceAreaID, ServiceAreaName: v.ServiceAreaName})
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Geography) ListOperatorServiceAreas(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	rows, err := a.queries.ListOperatorServiceAreas(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.OperatorServiceArea, 0, len(rows))
	for _, v := range rows {
		item := httpapi.OperatorServiceArea{CityId: v.CityID, CountryCode: v.CountryCode, CityName: v.CityName, CityActive: v.CityActive, CityRevision: strconv.FormatInt(v.CityRevision, 10)}
		if v.ServiceAreaID.Valid {
			item.ServiceAreaId = &v.ServiceAreaID.Int64
		}
		if v.ServiceAreaName.Valid {
			item.ServiceAreaName = &v.ServiceAreaName.String
		}
		if v.ServiceAreaActive.Valid {
			item.ServiceAreaActive = &v.ServiceAreaActive.Bool
		}
		if v.ServiceAreaRevision.Valid {
			revision := strconv.FormatInt(v.ServiceAreaRevision.Int64, 10)
			item.ServiceAreaRevision = &revision
		}
		out = append(out, item)
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Geography) CreateCity(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 4096, "name", "countryCode")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	name, _ := f["name"].(string)
	country, _ := f["countryCode"].(string)
	if name == "" || !httpapi.ValidTextField(name, 100) || !validCountryCode(country) {
		httpapi.WriteError(w, 400)
		return
	}
	id, err := a.queries.CreateCity(r.Context(), queries.CreateCityParams{OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true}, CountryCode: country, Name: name})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if id < 0 {
		writeMutationError(w, id)
		return
	}
	rows, err := a.queries.ListOperatorServiceAreas(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	for _, row := range rows {
		if row.CityID == id {
			httpapi.WriteJSON(w, 200, httpapi.City{Id: id, CountryCode: row.CountryCode, Name: row.CityName, Active: row.CityActive, Revision: strconv.FormatInt(row.CityRevision, 10)})
			return
		}
	}
	httpapi.WriteError(w, 503)
}

func (a Geography) UpdateCity(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 4096, "name", "countryCode", "active", "revision")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	name, _ := f["name"].(string)
	country, _ := f["countryCode"].(string)
	active, activeOK := f["active"].(bool)
	revision, revOK := parseRevision(f["revision"])
	if name == "" || !httpapi.ValidTextField(name, 100) || !validCountryCode(country) || !activeOK || !revOK {
		httpapi.WriteError(w, 400)
		return
	}
	next, err := a.queries.UpdateCity(r.Context(), queries.UpdateCityParams{OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true}, CityID: id, ExpectedRevision: revision, CountryCode: country, Name: name, Active: active})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if next < 0 {
		writeMutationError(w, next)
		return
	}
	rows, err := a.queries.ListOperatorServiceAreas(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	for _, row := range rows {
		if row.CityID == id {
			httpapi.WriteJSON(w, 200, httpapi.City{Id: id, CountryCode: row.CountryCode, Name: row.CityName, Active: row.CityActive, Revision: strconv.FormatInt(row.CityRevision, 10)})
			return
		}
	}
	httpapi.WriteError(w, 404)
}

func (a Geography) CreateServiceArea(w http.ResponseWriter, r *http.Request, cityId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(cityId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 2048, "name")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	name, _ := f["name"].(string)
	if name == "" || !httpapi.ValidTextField(name, 100) {
		httpapi.WriteError(w, 400)
		return
	}
	id, err := a.queries.CreateServiceArea(r.Context(), queries.CreateServiceAreaParams{OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true}, CityID: cityId, Name: name})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if id < 0 {
		writeMutationError(w, id)
		return
	}
	rows, err := a.queries.ListOperatorServiceAreas(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	for _, row := range rows {
		if row.ServiceAreaID.Valid && row.ServiceAreaID.Int64 == id {
			httpapi.WriteJSON(w, 200, toServiceArea(row))
			return
		}
	}
	httpapi.WriteError(w, 503)
}

func (a Geography) UpdateServiceArea(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 4096, "name", "active", "revision")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	name, _ := f["name"].(string)
	active, activeOK := f["active"].(bool)
	revision, valid := parseRevision(f["revision"])
	if name == "" || !httpapi.ValidTextField(name, 100) || !activeOK || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	next, err := a.queries.UpdateServiceArea(r.Context(), queries.UpdateServiceAreaParams{OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true}, ServiceAreaID: id, ExpectedRevision: revision, Name: name, Active: active})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if next < 0 {
		writeMutationError(w, next)
		return
	}
	rows, err := a.queries.ListOperatorServiceAreas(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	for _, row := range rows {
		if row.ServiceAreaID.Valid && row.ServiceAreaID.Int64 == id {
			httpapi.WriteJSON(w, 200, toServiceArea(row))
			return
		}
	}
	httpapi.WriteError(w, 404)
}

func toServiceArea(v queries.GeographyOperatorServiceArea) httpapi.ServiceArea {
	return httpapi.ServiceArea{Id: v.ServiceAreaID.Int64, CityId: v.CityID, Name: v.ServiceAreaName.String, Active: v.ServiceAreaActive.Bool, Revision: strconv.FormatInt(v.ServiceAreaRevision.Int64, 10)}
}

func writeMutationError(w http.ResponseWriter, code int64) {
	switch code {
	case -1:
		httpapi.WriteError(w, 400)
	case -2:
		httpapi.WriteError(w, 403)
	case -3:
		httpapi.WriteError(w, 409)
	case -4:
		httpapi.WriteError(w, 409)
	default:
		httpapi.WriteError(w, 404)
	}
}

func parseRevision(value any) (int64, bool) {
	raw, ok := value.(string)
	if !ok || raw == "" {
		return 0, false
	}
	revision, err := strconv.ParseInt(raw, 10, 64)
	return revision, err == nil && revision > 0 && strconv.FormatInt(revision, 10) == raw
}

func validCountryCode(value string) bool {
	return len(value) == 2 && value == strings.ToUpper(value) && value[0] >= 'A' && value[0] <= 'Z' && value[1] >= 'A' && value[1] <= 'Z'
}
