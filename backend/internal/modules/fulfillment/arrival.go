package fulfillment

import (
	"encoding/json"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func arrivalSubject(subject uuid.UUID) pgtype.UUID { return pgtype.UUID{Bytes: subject, Valid: true} }

// Database commands return a JSON object or a numeric HTTP status.
func writeArrivalResult(w http.ResponseWriter, raw []byte, err error) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var status int
	if json.Unmarshal(raw, &status) == nil {
		switch status {
		case 400, 404, 409:
			httpapi.WriteError(w, status)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	var object map[string]json.RawMessage
	if json.Unmarshal(raw, &object) != nil || object == nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func (a Fulfillment) RecordDeliveryArrival(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 1024, "latitude", "longitude", "challengeId")
	lat, latOK := locationNumber(fields["latitude"], 90)
	lon, lonOK := locationNumber(fields["longitude"], 180)
	challenge, challengeOK := httpapi.ParseCanonicalUUID(fields["challengeId"])
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) || !valid || !latOK || !lonOK || !challengeOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.RecordDeliveryArrival(r.Context(), queries.RecordDeliveryArrivalParams{
		Subject: arrivalSubject(subject), Target: id, Challenge: pgtype.UUID{Bytes: challenge, Valid: true}, Latitude: lat, Longitude: lon,
	})
	writeArrivalResult(w, raw, err)
}

func (a Fulfillment) GetDeliveryArrival(w http.ResponseWriter, r *http.Request, id int64, params httpapi.GetDeliveryArrivalParams) {
	actor := string(params.Actor)
	if !httpapi.ValidSafeID(id) || (actor != "customer" && actor != "captain" && actor != "operator") || len(r.URL.Query()["actor"]) != 1 {
		httpapi.WriteError(w, 400)
		return
	}
	var subject uuid.UUID
	var ok bool
	if actor == "operator" {
		subject, ok = a.requireOperator(w, r)
	} else {
		subject, ok = a.linkedSubject(w, r)
	}
	if !ok {
		return
	}
	raw, err := a.queries.ReadDeliveryArrival(r.Context(), queries.ReadDeliveryArrivalParams{Subject: arrivalSubject(subject), Target: id, Actor: actor})
	writeArrivalResult(w, raw, err)
}

func (a Fulfillment) AcknowledgeDeliveryArrival(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.AcknowledgeDeliveryArrival(r.Context(), queries.AcknowledgeDeliveryArrivalParams{Subject: arrivalSubject(subject), Target: id})
	writeArrivalResult(w, raw, err)
}

func (a Fulfillment) ResolveDeliveryArrival(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	fields, valid := httpapi.DecodeStringFields(r.Body, 4096, "resolution")
	explanation := fields["resolution"]
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) || !valid || explanation == "" || !httpapi.ValidTextField(explanation, 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ResolveDeliveryArrival(r.Context(), queries.ResolveDeliveryArrivalParams{Subject: arrivalSubject(subject), Target: id, Explanation: explanation})
	writeArrivalResult(w, raw, err)
}

func (a Fulfillment) ListDeliveryArrivalEscalations(w http.ResponseWriter, r *http.Request, params httpapi.ListDeliveryArrivalEscalationsParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	var before pgtype.Int8
	if params.Before != nil {
		if !httpapi.ValidSafeID(*params.Before) || len(r.URL.Query()["before"]) != 1 {
			httpapi.WriteError(w, 400)
			return
		}
		before = pgtype.Int8{Int64: *params.Before, Valid: true}
	}
	raw, err := a.queries.ListDeliveryArrivalEscalations(r.Context(), queries.ListDeliveryArrivalEscalationsParams{Subject: arrivalSubject(subject), BeforeID: before})
	writeArrivalResult(w, raw, err)
}

func (a Fulfillment) BeginDeliveryArrival(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.BeginDeliveryArrival(r.Context(), queries.BeginDeliveryArrivalParams{Subject: arrivalSubject(subject), Target: id})
	writeArrivalResult(w, raw, err)
}
