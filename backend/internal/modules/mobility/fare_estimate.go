package mobility

import (
	"encoding/json"
	"math"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"

	"github.com/riqobth/bthwani/backend/internal/modules/mobility/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validCoord(v float64, minVal, maxVal float64) bool {
	return !math.IsNaN(v) && !math.IsInf(v, 0) && v >= minVal && v <= maxVal
}

func validVehicleClass(raw string) bool {
	return raw == "economy" || raw == "comfort" || raw == "motorcycle"
}

func (a Mobility) EstimateRideFare(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireLinkedSubject(w, r); !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptionalNullable(
		r.Body,
		512,
		[]string{"pickupLatitude", "pickupLongitude", "dropoffLatitude", "dropoffLongitude"},
		[]string{"vehicleClass", "intermediateLatitude", "intermediateLongitude"},
		[]string{"intermediateLatitude", "intermediateLongitude"},
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	parseCoord := func(key string, minVal, maxVal float64) (float64, bool) {
		n, ok := fields[key].(json.Number)
		if !ok {
			return 0, false
		}
		v, err := n.Float64()
		if err != nil || !validCoord(v, minVal, maxVal) {
			return 0, false
		}
		return v, true
	}
	pLat, ok1 := parseCoord("pickupLatitude", -90, 90)
	pLng, ok2 := parseCoord("pickupLongitude", -180, 180)
	dLat, ok3 := parseCoord("dropoffLatitude", -90, 90)
	dLng, ok4 := parseCoord("dropoffLongitude", -180, 180)
	if !ok1 || !ok2 || !ok3 || !ok4 {
		httpapi.WriteError(w, 400)
		return
	}
	var iLat, iLng pgtype.Float8
	latRaw, hasLat := fields["intermediateLatitude"]
	lngRaw, hasLng := fields["intermediateLongitude"]
	if hasLat != hasLng {
		httpapi.WriteError(w, 400)
		return
	}
	if hasLat && !(latRaw == nil && lngRaw == nil) {
		lat, latOK := parseCoord("intermediateLatitude", -90, 90)
		lng, lngOK := parseCoord("intermediateLongitude", -180, 180)
		if !latOK || !lngOK {
			httpapi.WriteError(w, 400)
			return
		}
		iLat = pgtype.Float8{Float64: lat, Valid: true}
		iLng = pgtype.Float8{Float64: lng, Valid: true}
	}
	vClass := "economy"
	if rawClass, exists := fields["vehicleClass"]; exists {
		s, ok := rawClass.(string)
		if !ok || !validVehicleClass(s) {
			httpapi.WriteError(w, 400)
			return
		}
		vClass = s
	}
	raw, err := a.queries.EstimateRideFare(r.Context(), queries.EstimateRideFareParams{
		PickupLat:    pLat,
		PickupLng:    pLng,
		DropoffLat:   dLat,
		DropoffLng:   dLng,
		VehicleClass: vClass, IntermediateLat: iLat, IntermediateLng: iLng,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var status int
	if json.Unmarshal(raw, &status) == nil {
		if status == 400 {
			httpapi.WriteError(w, 400)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	var out httpapi.RideFareEstimate
	if json.Unmarshal(raw, &out) != nil || !out.IsEstimate {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
