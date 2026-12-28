package fulfillment

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validRadiusConfig(baseM, stepM, maxM int32) bool {
	return baseM >= 500 && baseM <= 10000 &&
		stepM >= 500 && stepM <= 10000 &&
		maxM >= 500 && maxM <= 30000 &&
		maxM >= baseM
}

func writeDispatchRadiusResult[T any](w http.ResponseWriter, raw []byte, err error) {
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

func (a Fulfillment) GetOrderDispatchRadius(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetDispatchRadiusState(r.Context(), queries.GetDispatchRadiusStateParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true},
		OrderID: id,
	})
	writeDispatchRadiusResult[httpapi.DispatchRadiusState](w, raw, err)
}

func (a Fulfillment) ExpandOrderDispatchRadius(w http.ResponseWriter, r *http.Request, id int64) {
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
		512,
		[]string{"originLatitude", "originLongitude"},
		[]string{"baseRadiusMeters", "stepMeters", "maxRadiusMeters"},
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	latNum, okLat := fields["originLatitude"].(json.Number)
	lngNum, okLng := fields["originLongitude"].(json.Number)
	if !okLat || !okLng {
		httpapi.WriteError(w, 400)
		return
	}
	lat, errLat := latNum.Float64()
	lng, errLng := lngNum.Float64()
	if errLat != nil || errLng != nil || !validLatLng(lat, lng) {
		httpapi.WriteError(w, 400)
		return
	}
	baseM, stepM, maxM := int32(2000), int32(1500), int32(10000)
	if raw, exists := fields["baseRadiusMeters"]; exists {
		v, okV := httpapi.ParseStrictInt32(raw, 500, 10000)
		if !okV {
			httpapi.WriteError(w, 400)
			return
		}
		baseM = v
	}
	if raw, exists := fields["stepMeters"]; exists {
		v, okV := httpapi.ParseStrictInt32(raw, 500, 10000)
		if !okV {
			httpapi.WriteError(w, 400)
			return
		}
		stepM = v
	}
	if raw, exists := fields["maxRadiusMeters"]; exists {
		v, okV := httpapi.ParseStrictInt32(raw, 500, 30000)
		if !okV {
			httpapi.WriteError(w, 400)
			return
		}
		maxM = v
	}
	if !validRadiusConfig(baseM, stepM, maxM) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ExpandDispatchRadius(r.Context(), queries.ExpandDispatchRadiusParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		OrderID:          id,
		OriginLat:        lat,
		OriginLng:        lng,
		BaseRadiusMeters: baseM,
		StepMeters:       stepM,
		MaxRadiusMeters:  maxM,
	})
	writeDispatchRadiusResult[httpapi.DispatchRadiusState](w, raw, err)
}
