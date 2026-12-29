package merchants

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeDraft(body io.Reader) (httpapi.StoreDraftInput, bool) {
	var input httpapi.StoreDraftInput
	fields, ok := httpapi.DecodeStringFields(body, 4096, "name", "requestId")
	if !ok {
		return input, false
	}
	id, validID := httpapi.ParseNonNilUUID(fields["requestId"])
	name := fields["name"]
	if !validID || name == "" ||
		!httpapi.ValidTextField(name, 100) {
		return input, false
	}
	return httpapi.StoreDraftInput{Name: name, RequestId: id}, true
}

func (a Merchants) CreateStoreDraft(w http.ResponseWriter, r *http.Request, _ httpapi.CreateStoreDraftParams) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, ok := decodeDraft(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	id, err := a.queries.CreateStoreDraft(r.Context(), merchantsqueries.CreateStoreDraftParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		RequestKey:  pgtype.UUID{Bytes: input.RequestId, Valid: true},
		DisplayName: input.Name,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case id == 0:
		httpapi.WriteError(w, 403)
	case id < 0:
		httpapi.WriteError(w, 409)
	default:
		httpapi.WriteJSON(w, 200, httpapi.Store{Id: id, Name: input.Name})
	}
}

func (a Merchants) GetDraftProfile(w http.ResponseWriter, r *http.Request, id int64) {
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
	row, err := a.queries.OwnerDraft(r.Context(), merchantsqueries.OwnerDraftParams{ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true}, ID: id})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, httpapi.DraftProfile{Name: row.Name, City: row.City, Activity: row.Activity, Address: row.Address, Revision: strconv.FormatInt(row.Revision, 10), Stage: httpapi.DraftProfileStage(row.Stage), CategoryId: categoryIDPointer(row.CategoryID), Latitude: draftCoordinate(row.DraftLatitude), Longitude: draftCoordinate(row.DraftLongitude), PublishLocation: row.PublishLocation})
}

func (a Merchants) SaveDraftProfile(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.SaveDraftProfileParams) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	// 500 Unicode code points can take 6000 bytes as escaped surrogate pairs.
	f, ok := httpapi.DecodeObjectFieldsWithOptionalNullable(r.Body, 8192,
		[]string{"name", "city", "address", "stage", "revision", "categoryId"},
		[]string{"latitude", "longitude", "publishLocation"}, []string{"categoryId", "latitude", "longitude"})
	revisionText, rv := f["revision"].(string)
	revision, err := strconv.ParseInt(revisionText, 10, 64)
	name, n := f["name"].(string)
	city, c := f["city"].(string)
	address, ad := f["address"].(string)
	stage, st := f["stage"].(string)
	var category pgtype.Int8
	if f["categoryId"] != nil {
		id, valid := httpapi.ParseStrictInt64(f["categoryId"], 1, 9007199254740991)
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		category = pgtype.Int8{Int64: id, Valid: true}
	}
	var lat, lon pgtype.Float8
	consent := false
	if v, exists := f["publishLocation"]; exists {
		var valid bool
		consent, valid = v.(bool)
		if !valid {
			ok = false
		}
	}
	if f["latitude"] != nil || f["longitude"] != nil {
		a, aOK := f["latitude"].(json.Number)
		b, bOK := f["longitude"].(json.Number)
		x, xErr := a.Float64()
		y, yErr := b.Float64()
		if !aOK || !bOK || xErr != nil || yErr != nil {
			ok = false
		}
		lat = pgtype.Float8{Float64: x, Valid: true}
		lon = pgtype.Float8{Float64: y, Valid: true}
	}
	if _, valid := discoveryPoint(lat, lon); !valid || (consent && (stage != "submitted" || !lat.Valid)) {
		ok = false
	}
	if !ok || !rv || err != nil || revision < 1 || strconv.FormatInt(revision, 10) != revisionText ||
		!n || name == "" || !httpapi.ValidTextField(name, 100) || !c || !httpapi.ValidTextField(city, 80) ||
		!ad || !httpapi.ValidTextField(address, 240) ||
		!st || (stage != "draft" && stage != "submitted") || (stage == "submitted" && (city == "" || address == "" || !category.Valid)) {
		httpapi.WriteError(w, 400)
		return
	}
	if _, linked := a.requireLinkedPersonID(w, r, subject); !linked {
		return
	}
	next, err := a.queries.SaveDraft(r.Context(), merchantsqueries.SaveDraftParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Expected: revision, DisplayName: name,
		City: city, Address: address, CategoryID: category, Stage: stage, Latitude: lat, Longitude: lon, PublishLocation: consent,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == 0:
		httpapi.WriteError(w, 404)
	case next < 0:
		httpapi.WriteError(w, 409)
	default:
		row, readErr := a.queries.OwnerDraft(r.Context(), merchantsqueries.OwnerDraftParams{ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true}, ID: id})
		if readErr != nil {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, httpapi.DraftProfile{Name: row.Name, City: row.City, Address: row.Address, Activity: row.Activity,
			Stage: httpapi.DraftProfileStage(row.Stage), Revision: strconv.FormatInt(row.Revision, 10), CategoryId: categoryIDPointer(row.CategoryID), Latitude: draftCoordinate(row.DraftLatitude), Longitude: draftCoordinate(row.DraftLongitude), PublishLocation: row.PublishLocation})
	}
}

func draftCoordinate(value pgtype.Float8) *float64 {
	if !value.Valid {
		return nil
	}
	return &value.Float64
}
