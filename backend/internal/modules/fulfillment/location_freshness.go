package fulfillment

import (
	"context"
	"encoding/json"
	"math"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validThresholdMinutes(raw *int) (int32, bool) {
	if raw == nil {
		return 15, true
	}
	if *raw < 1 || *raw > 120 {
		return 0, false
	}
	return int32(*raw), true
}

func validLatLng(lat, lng float64) bool {
	return !math.IsNaN(lat) && !math.IsInf(lat, 0) && lat >= -90 && lat <= 90 &&
		!math.IsNaN(lng) && !math.IsInf(lng, 0) && lng >= -180 && lng <= 180
}

func writeFreshnessResult[T any](w http.ResponseWriter, raw []byte, err error) {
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

// RunScheduledStaleCaptainEvaluation marks available Captains whose location heartbeat
// has exceeded thresholdMinutes as stale_location_excluded without exposing GPS coordinates.
func RunScheduledStaleCaptainEvaluation(ctx context.Context, db *pgxpool.Pool, thresholdMinutes int32) (httpapi.StaleCaptainEvaluation, error) {
	var out httpapi.StaleCaptainEvaluation
	if thresholdMinutes < 1 || thresholdMinutes > 120 {
		thresholdMinutes = 15
	}
	raw, err := queries.New(db).EvaluateStaleCaptains(ctx, queries.EvaluateStaleCaptainsParams{
		Subject:          pgtype.UUID{},
		ThresholdMinutes: thresholdMinutes,
	})
	if err != nil {
		return out, err
	}
	if err := json.Unmarshal(raw, &out); err != nil {
		return out, err
	}
	return out, nil
}

func (a Fulfillment) GetCaptainLocationFreshness(w http.ResponseWriter, r *http.Request, params httpapi.GetCaptainLocationFreshnessParams) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	threshold, okT := validThresholdMinutes(params.ThresholdMinutes)
	if !okT {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetCaptainFreshnessStatus(r.Context(), queries.GetCaptainFreshnessStatusParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		ThresholdMinutes: threshold,
	})
	writeFreshnessResult[httpapi.CaptainFreshnessStatus](w, raw, err)
}

func (a Fulfillment) RecordCaptainLocationHeartbeat(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 512, "latitude", "longitude")
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	latNum, okLat := fields["latitude"].(json.Number)
	lngNum, okLng := fields["longitude"].(json.Number)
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
	raw, err := a.queries.RecordCaptainHeartbeat(r.Context(), queries.RecordCaptainHeartbeatParams{
		Subject:   pgtype.UUID{Bytes: subject, Valid: true},
		Latitude:  lat,
		Longitude: lng,
	})
	writeFreshnessResult[httpapi.CaptainFreshnessStatus](w, raw, err)
}

func (a Fulfillment) ListStaleCaptains(w http.ResponseWriter, r *http.Request, params httpapi.ListStaleCaptainsParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	threshold, okT := validThresholdMinutes(params.ThresholdMinutes)
	if !okT {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ListStaleCaptains(r.Context(), queries.ListStaleCaptainsParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		ThresholdMinutes: threshold,
	})
	writeFreshnessResult[[]httpapi.CaptainFreshnessStatus](w, raw, err)
}

func (a Fulfillment) EvaluateStaleCaptains(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	threshold := int32(15)
	if r.ContentLength > 0 {
		if !httpapi.ValidJSONContentType(r) {
			httpapi.WriteError(w, 400)
			return
		}
		fields, valid := httpapi.DecodeObjectFieldsWithOptional(r.Body, 256, nil, []string{"thresholdMinutes"})
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		if rawT, exists := fields["thresholdMinutes"]; exists {
			t, okT := httpapi.ParseStrictInt32(rawT, 1, 120)
			if !okT {
				httpapi.WriteError(w, 400)
				return
			}
			threshold = t
		}
	}
	raw, err := a.queries.EvaluateStaleCaptains(r.Context(), queries.EvaluateStaleCaptainsParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		ThresholdMinutes: threshold,
	})
	writeFreshnessResult[httpapi.StaleCaptainEvaluation](w, raw, err)
}
