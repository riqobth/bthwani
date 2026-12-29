package commerce

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func writeOrderAttentionPolicy(w http.ResponseWriter, raw []byte, err error, allowNull bool) {
	w.Header().Set("Cache-Control", "no-store")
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
	case "null":
		if allowNull {
			httpapi.WriteJSON(w, 200, nil)
			return
		}
	}
	var p httpapi.OrderAttentionPolicy
	if json.Unmarshal(raw, &p) != nil || p.Version < 1 || p.Version > 9007199254740991 ||
		p.PublishedAt.IsZero() || p.ReminderSeconds < 60 || p.ReminderSeconds >= p.AcceptEscalationSeconds ||
		p.AcceptEscalationSeconds > 2592000 || p.PickupEscalationSeconds < 60 || p.PickupEscalationSeconds > 2592000 {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, p)
}

func (a Commerce) GetOperatorOrderAttentionPolicy(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetOperatorOrderAttentionPolicy(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	writeOrderAttentionPolicy(w, raw, err, true)
}

func (a Commerce) PublishOperatorOrderAttentionPolicy(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if r.Body == nil || !httpapi.ValidJSONContentType(r) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "expectedVersion", "reminderSeconds", "acceptEscalationSeconds", "pickupEscalationSeconds")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	key, _ := fields["requestId"].(string)
	id, idOK := httpapi.ParseCanonicalUUID(key)
	version, vOK := httpapi.ParseStrictInt64(fields["expectedVersion"], 0, 9007199254740990)
	reminder, rOK := httpapi.ParseStrictInt32(fields["reminderSeconds"], 60, 2592000)
	accept, aOK := httpapi.ParseStrictInt32(fields["acceptEscalationSeconds"], 60, 2592000)
	pickup, pOK := httpapi.ParseStrictInt32(fields["pickupEscalationSeconds"], 60, 2592000)
	if !idOK || !vOK || !rOK || !aOK || !pOK || reminder >= accept {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublishOperatorOrderAttentionPolicy(r.Context(), queries.PublishOperatorOrderAttentionPolicyParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestKey: pgtype.UUID{Bytes: id, Valid: true}, ExpectedVersion: version,
		ReminderSeconds: reminder, AcceptEscalationSeconds: accept, PickupEscalationSeconds: pickup,
	})
	writeOrderAttentionPolicy(w, raw, err, false)
}

func (a Commerce) GetOperatorOrderAttentionStatus(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetOperatorOrderAttentionStatus(r.Context(), queries.GetOperatorOrderAttentionStatusParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id,
	})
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
	}
	var result httpapi.OrderAttentionStatus
	if json.Unmarshal(raw, &result) != nil || result.OrderId != id ||
		(result.PolicyVersion != nil && !httpapi.ValidSafeID(*result.PolicyVersion)) ||
		(result.PolicyVersion == nil && (result.ReminderDueAt != nil || result.AcceptEscalationDueAt != nil || result.PickupEscalationDueAt != nil)) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}
