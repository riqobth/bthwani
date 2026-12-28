package geography

import (
	"encoding/json"
	"math"
	"net/http"
	"regexp"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/geography/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var geofenceCurrencyPattern = regexp.MustCompile(`^[A-Z]{3}$`)

func validGeoCoord(lat, lng float64) bool {
	return !math.IsNaN(lat) && !math.IsInf(lat, 0) &&
		!math.IsNaN(lng) && !math.IsInf(lng, 0) &&
		lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180
}

func writeGeofenceResult[T any](w http.ResponseWriter, raw []byte, err error) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var status int
	if json.Unmarshal(raw, &status) == nil {
		switch status {
		case 400, 403, 404, 409:
			httpapi.WriteError(w, status)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	var payload T
	if json.Unmarshal(raw, &payload) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, payload)
}

func (a Geography) ListServiceAreaGeofences(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.ListServiceAreaGeofences(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	writeGeofenceResult[[]httpapi.ServiceAreaGeofence](w, raw, err)
}

func (a Geography) SetServiceAreaGeofence(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(
		r.Body,
		16384,
		[]string{"geometryKind", "baseFeeMinor", "currency"},
		[]string{"centerLat", "centerLng", "radiusMeters", "polygonPoints", "expectedRevision"},
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	kind, okKind := fields["geometryKind"].(string)
	currency, okCurr := fields["currency"].(string)
	baseFee, okFee := httpapi.ParseStrictInt64(fields["baseFeeMinor"], 0, 9007199254740991)
	if !okKind || (kind != "circle" && kind != "polygon") || !okCurr || !geofenceCurrencyPattern.MatchString(currency) || !okFee {
		httpapi.WriteError(w, 400)
		return
	}
	params := queries.SetServiceAreaGeofenceParams{
		Subject:      pgtype.UUID{Bytes: subject, Valid: true},
		TargetArea:   id,
		GeometryKind: kind,
		BaseFeeMinor: baseFee,
		Currency:     currency,
	}
	if rawRev, exists := fields["expectedRevision"]; exists {
		revStr, isStr := rawRev.(string)
		if !isStr {
			httpapi.WriteError(w, 400)
			return
		}
		rev, okRev := parseRevision(revStr)
		if !okRev {
			httpapi.WriteError(w, 400)
			return
		}
		params.ExpectedRevision = pgtype.Int8{Int64: rev, Valid: true}
	}
	if kind == "circle" {
		if _, hasPoly := fields["polygonPoints"]; hasPoly {
			httpapi.WriteError(w, 400)
			return
		}
		lat, okLat := fields["centerLat"].(float64)
		lng, okLng := fields["centerLng"].(float64)
		radius, okRad := httpapi.ParseStrictInt32(fields["radiusMeters"], 50, 100000)
		if !okLat || !okLng || !validGeoCoord(lat, lng) || !okRad {
			httpapi.WriteError(w, 400)
			return
		}
		params.CenterLat = pgtype.Float8{Float64: lat, Valid: true}
		params.CenterLng = pgtype.Float8{Float64: lng, Valid: true}
		params.RadiusMeters = pgtype.Int4{Int32: radius, Valid: true}
	} else {
		_, hasLat := fields["centerLat"]
		_, hasLng := fields["centerLng"]
		_, hasRad := fields["radiusMeters"]
		if hasLat || hasLng || hasRad {
			httpapi.WriteError(w, 400)
			return
		}
		rawPoints, hasPoly := fields["polygonPoints"]
		if !hasPoly {
			httpapi.WriteError(w, 400)
			return
		}
		rawList, okList := rawPoints.([]any)
		if !okList || len(rawList) < 3 || len(rawList) > 64 {
			httpapi.WriteError(w, 400)
			return
		}
		points := make([]httpapi.GeoPoint, 0, len(rawList))
		seen := make(map[[2]float64]struct{}, len(rawList))
		for _, item := range rawList {
			obj, okObj := item.(map[string]any)
			if !okObj || len(obj) != 2 {
				httpapi.WriteError(w, 400)
				return
			}
			lat, okLat := obj["lat"].(float64)
			lng, okLng := obj["lng"].(float64)
			if !okLat || !okLng || !validGeoCoord(lat, lng) {
				httpapi.WriteError(w, 400)
				return
			}
			seen[[2]float64{lat, lng}] = struct{}{}
			points = append(points, httpapi.GeoPoint{Lat: lat, Lng: lng})
		}
		if len(seen) < 3 {
			httpapi.WriteError(w, 400)
			return
		}
		polyJSON, err := json.Marshal(points)
		if err != nil {
			httpapi.WriteError(w, 400)
			return
		}
		params.PolygonPoints = polyJSON
	}
	raw, err := a.queries.SetServiceAreaGeofence(r.Context(), params)
	writeGeofenceResult[httpapi.ServiceAreaGeofence](w, raw, err)
}

func (a Geography) ResolveDeliveryZone(w http.ResponseWriter, r *http.Request, params httpapi.ResolveDeliveryZoneParams) {
	if !validGeoCoord(params.Lat, params.Lng) {
		httpapi.WriteError(w, 400)
		return
	}
	qParams := queries.ResolveDeliveryZoneParams{
		Latitude:  params.Lat,
		Longitude: params.Lng,
	}
	if params.CityId != nil {
		if !httpapi.ValidSafeID(*params.CityId) {
			httpapi.WriteError(w, 400)
			return
		}
		qParams.FilterCityID = pgtype.Int8{Int64: *params.CityId, Valid: true}
	}
	raw, err := a.queries.ResolveDeliveryZone(r.Context(), qParams)
	writeGeofenceResult[httpapi.DeliveryZoneResolution](w, raw, err)
}
