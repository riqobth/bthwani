package commerce

import (
	"bytes"
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validSafetyReceipt(r httpapi.OrderSafetyReceipt, id int64) bool {
	return r.OrderId == id && httpapi.ValidSafeID(r.Version) && httpapi.ValidSafeID(r.ActorId) &&
		httpapi.ValidSafeID(r.OrderRevision) && r.RequestId != ([16]byte{}) && r.Action.Valid() &&
		r.Reason != "" && httpapi.ValidTextField(r.Reason, 1000) && !r.CreatedAt.IsZero()
}

func writeSafetyResult[T any](w http.ResponseWriter, raw []byte, err error, fields int, valid func(T) bool) {
	w.Header().Set("Cache-Control", "no-store")
	if code, ok := httpapi.PGErrorCode(err); ok && code == "BS002" {
		httpapi.WriteError(w, 409)
		return
	}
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
	var keys map[string]json.RawMessage
	var result T
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	if json.Unmarshal(raw, &keys) != nil || len(keys) != fields || decoder.Decode(&result) != nil || !valid(result) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}

func (a Commerce) GetParticipantOrderSafety(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ParticipantOrderSafety(r.Context(), queries.ParticipantOrderSafetyParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id})
	writeSafetyResult(w, raw, err, 2, func(v httpapi.ParticipantOrderSafety) bool { return v.OrderId == id })
}

func (a Commerce) GetOperatorOrderSafety(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorOrderSafety(r.Context(), queries.OperatorOrderSafetyParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id})
	writeSafetyResult(w, raw, err, 5, func(v httpapi.OperatorOrderSafety) bool {
		if v.OrderId != id || v.Version < 0 || v.Version > 9007199254740991 {
			return false
		}
		if v.Version == 0 {
			return v.Receipt == nil && !v.Active && !v.Reviewed
		}
		if v.Receipt == nil {
			return false
		}
		b, err := json.Marshal(v.Receipt)
		var receipt httpapi.OrderSafetyReceipt
		return err == nil && json.Unmarshal(b, &receipt) == nil && validSafetyReceipt(receipt, id) && receipt.Version == v.Version &&
			v.Active == (string(receipt.Action) == "hold") && (!v.Reviewed || v.Active)
	})
}

func (a Commerce) CommandOperatorOrderSafety(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	f, valid := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "expectedVersion", "action", "reason")
	key, _ := f["requestId"].(string)
	request, keyOK := httpapi.ParseCanonicalUUID(key)
	version, versionOK := httpapi.ParseStrictInt64(f["expectedVersion"], 0, 9007199254740990)
	action, _ := f["action"].(string)
	reason, _ := f["reason"].(string)
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) || !valid || !keyOK || !versionOK ||
		(action != "hold" && action != "release") || reason == "" || !httpapi.ValidTextField(reason, 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CommandOrderSafety(r.Context(), queries.CommandOrderSafetyParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Expected: version, RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Action: action, Reason: reason})
	writeSafetyResult(w, raw, err, 8, func(v httpapi.OrderSafetyReceipt) bool {
		return validSafetyReceipt(v, id) && v.Version == version+1 && v.RequestId == request && string(v.Action) == action && v.Reason == reason
	})
}

func (a Commerce) GetParticipantOrderSafetyBatch(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 2048, "orderIds")
	values, isArray := fields["orderIds"].([]any)
	if !valid || !isArray || len(values) < 1 || len(values) > 50 {
		httpapi.WriteError(w, 400)
		return
	}
	ids := make([]int64, 0, len(values))
	seen := make(map[int64]bool, len(values))
	for _, value := range values {
		id, ok := httpapi.ParseStrictInt64(value, 1, 9007199254740991)
		if !ok || seen[id] {
			httpapi.WriteError(w, 400)
			return
		}
		seen[id] = true
		ids = append(ids, id)
	}
	raw, err := a.queries.ParticipantOrderSafetyBatch(r.Context(), queries.ParticipantOrderSafetyBatchParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Targets: ids})
	writeSafetyResult(w, raw, err, 1, func(batch httpapi.ParticipantOrderSafetyBatch) bool {
		if len(batch.Items) != len(ids) {
			return false
		}
		for i, item := range batch.Items {
			if item.OrderId != ids[i] {
				return false
			}
		}
		return true
	})
}
