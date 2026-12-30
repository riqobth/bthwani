package mobility

import (
	"encoding/json"
	"net/http"
	"sync"
	"time"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/mobility/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// Bound public database work per process. Deployment ingress must also enforce
// distributed abuse limits across replicas.
type rideTrackingLimiter struct {
	mu     sync.Mutex
	last   time.Time
	tokens float64
}

var publicRideTrackingLimit = rideTrackingLimiter{tokens: 200}

func (l *rideTrackingLimiter) allow(now time.Time) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	if !l.last.IsZero() && now.After(l.last) {
		l.tokens = min(200, l.tokens+now.Sub(l.last).Seconds()*100)
	}
	if now.After(l.last) {
		l.last = now
	}
	if l.tokens < 1 {
		return false
	}
	l.tokens--
	return true
}

func writeRideTrackingState(w http.ResponseWriter, raw []byte, err error) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var state httpapi.PassengerRideTrackingState
	var fields map[string]json.RawMessage
	if json.Unmarshal(raw, &state) != nil || json.Unmarshal(raw, &fields) != nil || len(fields) != 3 ||
		fields["version"] == nil || fields["active"] == nil || fields["expiresAt"] == nil ||
		string(fields["version"]) == "null" || string(fields["active"]) == "null" ||
		state.Version < 0 || state.Version > 9007199254740991 ||
		(state.Version == 0 && (state.ExpiresAt != nil || state.Active)) ||
		(state.Version > 0 && (state.ExpiresAt == nil || state.ExpiresAt.IsZero())) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, state)
}

func (a Mobility) GetCustomerPassengerRideTracking(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadCustomerRideTracking(r.Context(), queries.ReadCustomerRideTrackingParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id})
	writeRideTrackingState(w, raw, err)
}

func (a Mobility) ChangeCustomerPassengerRideTracking(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptionalNullable(r.Body, 2048, []string{"expectedVersion", "action"}, []string{"token", "rideRevision", "pickupAddress", "dropoffAddress", "intermediateAddress"}, []string{"intermediateAddress"})
	version, valid := httpapi.ParseStrictInt64(fields["expectedVersion"], 0, 9007199254740990)
	action, _ := fields["action"].(string)
	if !ok || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	params := queries.ChangeCustomerRideTrackingParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Expected: version}
	switch action {
	case "create":
		hash, validHash := httpapi.BearerTokenHash(fields["token"])
		revision, validRevision := httpapi.ParseStrictInt64(fields["rideRevision"], 1, 9007199254740991)
		pickup, pickupOK := fields["pickupAddress"].(string)
		dropoff, dropoffOK := fields["dropoffAddress"].(string)
		var intermediate pgtype.Text
		if raw, exists := fields["intermediateAddress"]; exists && raw != nil {
			address, validAddress := raw.(string)
			if !validAddress || address == "" || !httpapi.ValidTextField(address, 240) {
				httpapi.WriteError(w, 400)
				return
			}
			intermediate = pgtype.Text{String: address, Valid: true}
		}
		if !validHash || !validRevision || !pickupOK || !dropoffOK || pickup == "" || dropoff == "" || !httpapi.ValidTextField(pickup, 240) || !httpapi.ValidTextField(dropoff, 240) {
			httpapi.WriteError(w, 400)
			return
		}
		params.Hash = pgtype.Text{String: hash, Valid: true}
		params.ReviewedRevision = pgtype.Int8{Int64: revision, Valid: true}
		params.Pickup = pgtype.Text{String: pickup, Valid: true}
		params.Dropoff = pgtype.Text{String: dropoff, Valid: true}
		params.Intermediate = intermediate
	case "revoke":
		if len(fields) != 2 {
			httpapi.WriteError(w, 400)
			return
		}
	default:
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ChangeCustomerRideTracking(r.Context(), params)
	writeRideTrackingState(w, raw, err)
}

func (a Mobility) ReadPublicPassengerRideTracking(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Referrer-Policy", "no-referrer")
	if len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	if !publicRideTrackingLimit.allow(time.Now()) {
		w.Header().Set("Retry-After", "1")
		httpapi.WriteError(w, 429)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 1024, "token")
	hash, valid := httpapi.BearerTokenHash(fields["token"])
	if !ok || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadPublicRideTracking(r.Context(), hash)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	var result httpapi.PublicPassengerRideTracking
	var keys map[string]json.RawMessage
	if json.Unmarshal(raw, &result) != nil || json.Unmarshal(raw, &keys) != nil || len(keys) != 5 ||
		(result.Status != "assigned" && result.Status != "arrived" && result.Status != "in_progress") ||
		result.PickupAddress == "" || result.DropoffAddress == "" ||
		!httpapi.ValidTextField(result.PickupAddress, 240) || !httpapi.ValidTextField(result.DropoffAddress, 240) ||
		!result.ExpiresAt.After(time.Now()) {
		httpapi.WriteError(w, 404)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}
