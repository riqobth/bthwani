package geography

import (
	"context"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/geography/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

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
	mutateGeography(a, w, r, func(ctx context.Context, q *queries.Queries) (httpapi.City, int64, error) {
		id, err := q.CreateCity(ctx, queries.CreateCityParams{OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true}, CountryCode: country, Name: name})
		if err != nil || id <= 0 {
			return httpapi.City{}, id, err
		}
		row, err := q.ReadOperatorCity(ctx, id)
		return httpapi.City{Id: row.CityID, CountryCode: row.CountryCode, Name: row.CityName, Active: row.CityActive, Revision: strconv.FormatInt(row.CityRevision, 10)}, id, err
	})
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
	mutateGeography(a, w, r, func(ctx context.Context, q *queries.Queries) (httpapi.City, int64, error) {
		next, err := q.UpdateCity(ctx, queries.UpdateCityParams{OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true}, CityID: id, ExpectedRevision: revision, CountryCode: country, Name: name, Active: active})
		if err != nil || next <= 0 {
			return httpapi.City{}, next, err
		}
		row, err := q.ReadOperatorCity(ctx, id)
		return httpapi.City{Id: row.CityID, CountryCode: row.CountryCode, Name: row.CityName, Active: row.CityActive, Revision: strconv.FormatInt(row.CityRevision, 10)}, next, err
	})
}
