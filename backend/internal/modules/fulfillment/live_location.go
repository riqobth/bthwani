package fulfillment

import (
	"encoding/json"
	"errors"
	"math"
	"net/http"
	"time"

	"github.com/google/uuid"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func locationNumber(value any, limit float64) (float64, bool) {
	n, ok := value.(json.Number)
	if !ok {
		return 0, false
	}
	v, err := n.Float64()
	return v, err == nil && !math.IsNaN(v) && !math.IsInf(v, 0) && v >= -limit && v <= limit
}

func (a Fulfillment) WriteCaptainLiveLocation(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 1024, "latitude", "longitude", "sessionId")
	key, keyOK := locationSession(fields["sessionId"])
	lat, latOK := locationNumber(fields["latitude"], 90)
	lon, lonOK := locationNumber(fields["longitude"], 180)
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) || !valid || !latOK || !lonOK || !keyOK {
		httpapi.WriteError(w, 400)
		return
	}
	status, err := a.queries.WriteLiveLocation(r.Context(), queries.WriteLiveLocationParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, SessionKey: pgtype.UUID{Bytes: key, Valid: true}, Latitude: lat, Longitude: lon,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if status != 200 {
		httpapi.WriteError(w, int(status))
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, httpapi.LiveLocationState{State: "saved"})
}

func (a Fulfillment) ClearCaptainLiveLocation(w http.ResponseWriter, r *http.Request, id int64, params httpapi.ClearCaptainLiveLocationParams) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	if values, present := r.URL.Query()["sessionId"]; present && (len(values) != 1 || params.SessionId == nil) {
		httpapi.WriteError(w, 400)
		return
	}
	var status int32
	var err error
	if params.SessionId != nil {
		key := [16]byte(*params.SessionId)
		if key == [16]byte{} {
			httpapi.WriteError(w, 400)
			return
		}
		status, err = a.queries.ClearLiveLocationSession(r.Context(), queries.ClearLiveLocationSessionParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, SessionKey: pgtype.UUID{Bytes: key, Valid: true},
		})
	} else {
		status, err = a.queries.ClearLiveLocation(r.Context(), queries.ClearLiveLocationParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id,
		})
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if status != 200 {
		httpapi.WriteError(w, int(status))
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, httpapi.LiveLocationState{State: "cleared"})
}

func (a Fulfillment) GetCustomerLiveLocation(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadLiveLocation(r.Context(), queries.ReadLiveLocationParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id,
	})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	var result struct {
		Latitude  float64   `json:"latitude"`
		Longitude float64   `json:"longitude"`
		UpdatedAt time.Time `json:"updated_at"`
	}
	if err != nil || json.Unmarshal(raw, &result) != nil || result.UpdatedAt.IsZero() {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, httpapi.LiveLocation{Latitude: result.Latitude, Longitude: result.Longitude, UpdatedAt: result.UpdatedAt})
}

func locationSession(value any) (uuid.UUID, bool) {
	raw, ok := value.(string)
	if !ok {
		return uuid.Nil, false
	}
	id, err := uuid.Parse(raw)
	return id, err == nil && id != uuid.Nil && id.String() == raw
}

func (a Fulfillment) StartCaptainLiveLocation(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 1024, "sessionId")
	key, keyOK := locationSession(fields["sessionId"])
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) || !valid || !keyOK {
		httpapi.WriteError(w, 400)
		return
	}
	status, err := a.queries.StartLiveLocation(r.Context(), queries.StartLiveLocationParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, SessionKey: pgtype.UUID{Bytes: key, Valid: true},
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if status != 200 {
		httpapi.WriteError(w, int(status))
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, httpapi.LiveLocationState{State: "started"})
}
