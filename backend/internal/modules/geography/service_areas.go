package geography

import (
	"context"
	"net/http"
	"strconv"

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

func (a Geography) ListPublicCities(w http.ResponseWriter, r *http.Request) {
	rows, err := a.queries.ListPublicCities(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.PublicCity, 0, len(rows))
	for _, v := range rows {
		out = append(out, httpapi.PublicCity{Id: v.ID, CountryCode: v.CountryCode, Name: v.Name})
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
	mutateGeography(a, w, r, func(ctx context.Context, q *queries.Queries) (httpapi.ServiceArea, int64, error) {
		id, err := q.CreateServiceArea(ctx, queries.CreateServiceAreaParams{OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true}, CityID: cityId, Name: name})
		if err != nil || id <= 0 {
			return httpapi.ServiceArea{}, id, err
		}
		row, err := q.ReadOperatorServiceArea(ctx, id)
		return httpapi.ServiceArea{Id: row.ServiceAreaID.Int64, CityId: row.CityID, Name: row.ServiceAreaName.String, Active: row.ServiceAreaActive.Bool, Revision: strconv.FormatInt(row.ServiceAreaRevision.Int64, 10)}, id, err
	})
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
	mutateGeography(a, w, r, func(ctx context.Context, q *queries.Queries) (httpapi.ServiceArea, int64, error) {
		next, err := q.UpdateServiceArea(ctx, queries.UpdateServiceAreaParams{OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true}, ServiceAreaID: id, ExpectedRevision: revision, Name: name, Active: active})
		if err != nil || next <= 0 {
			return httpapi.ServiceArea{}, next, err
		}
		row, err := q.ReadOperatorServiceArea(ctx, id)
		return httpapi.ServiceArea{Id: row.ServiceAreaID.Int64, CityId: row.CityID, Name: row.ServiceAreaName.String, Active: row.ServiceAreaActive.Bool, Revision: strconv.FormatInt(row.ServiceAreaRevision.Int64, 10)}, next, err
	})
}
