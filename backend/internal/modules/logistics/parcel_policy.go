package logistics

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/logistics/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var (
	parcelPolicyItemTypes     = map[string]bool{"documents": true, "food": true, "electronics": true, "clothing": true, "other": true}
	parcelPolicySizeClasses   = map[string]bool{"small": true, "medium": true, "large": true, "oversized": true}
	parcelPolicyReturnReasons = map[string]bool{"recipient_unavailable": true, "invalid_address": true, "recipient_refused": true, "damaged": true, "other": true}
)

func parcelPolicyChoices(value any, allowed map[string]bool, allowEmpty bool) ([]string, bool) {
	values, ok := value.([]any)
	if !ok || (!allowEmpty && len(values) == 0) || len(values) > len(allowed) {
		return nil, false
	}
	result := make([]string, 0, len(values))
	seen := make(map[string]bool, len(values))
	for _, raw := range values {
		item, ok := raw.(string)
		if !ok || !allowed[item] || seen[item] {
			return nil, false
		}
		seen[item] = true
		result = append(result, item)
	}
	return result, true
}

func writeParcelPolicyResult(w http.ResponseWriter, raw []byte, err error) {
	if err != nil {
		if code, ok := httpapi.PGErrorCode(err); ok {
			switch code {
			case "42501":
				httpapi.WriteError(w, 403)
				return
			case "22023", "22P02":
				httpapi.WriteError(w, 400)
				return
			case "23505", "40001":
				httpapi.WriteError(w, 409)
				return
			}
		}
		httpapi.WriteError(w, 503)
		return
	}
	if !json.Valid(raw) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func (l *Logistics) getParcelPolicy(w http.ResponseWriter, r *http.Request, operator bool) {
	auth := l.requireLinkedSubject
	if operator {
		auth = l.requireOperator
	}
	subject, ok := auth(w, r)
	if !ok {
		return
	}
	raw, err := l.queries.GetParcelPolicy(r.Context(), queries.GetParcelPolicyParams{
		Subject:    pgtype.UUID{Bytes: subject, Valid: true},
		IsOperator: operator,
	})
	writeParcelPolicyResult(w, raw, err)
}

func (l *Logistics) GetCustomerParcelPolicy(w http.ResponseWriter, r *http.Request) {
	l.getParcelPolicy(w, r, false)
}

func (l *Logistics) GetOperatorParcelPolicy(w http.ResponseWriter, r *http.Request) {
	l.getParcelPolicy(w, r, true)
}

func (l *Logistics) PublishOperatorParcelPolicy(w http.ResponseWriter, r *http.Request) {
	subject, ok := l.requireOperator(w, r)
	if !ok {
		return
	}
	if r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 8192, "requestId", "expectedVersion", "allowedItemTypes", "allowedSizeClasses", "maxWeightGrams", "allowFragile", "returnReasons")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	key, ok := fields["requestId"].(string)
	id, validID := httpapi.ParseCanonicalUUID(key)
	if !ok || !validID {
		httpapi.WriteError(w, 400)
		return
	}
	version, vok := httpapi.ParseStrictInt64(fields["expectedVersion"], 0, 9007199254740990)
	weight, wok := httpapi.ParseStrictInt32(fields["maxWeightGrams"], 1, 500000)
	allowFragile, fok := fields["allowFragile"].(bool)
	items, iok := parcelPolicyChoices(fields["allowedItemTypes"], parcelPolicyItemTypes, false)
	sizes, sok := parcelPolicyChoices(fields["allowedSizeClasses"], parcelPolicySizeClasses, false)
	reasons, rok := parcelPolicyChoices(fields["returnReasons"], parcelPolicyReturnReasons, true)
	if !vok || !wok || !fok || !iok || !sok || !rok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := l.queries.PublishParcelPolicy(r.Context(), queries.PublishParcelPolicyParams{
		Subject:            pgtype.UUID{Bytes: subject, Valid: true},
		RequestID:          pgtype.UUID{Bytes: id, Valid: true},
		ExpectedVersion:    version,
		AllowedItemTypes:   items,
		AllowedSizeClasses: sizes,
		MaxWeightGrams:     weight,
		AllowFragile:       allowFragile,
		ReturnReasons:      reasons,
	})
	writeParcelPolicyResult(w, raw, err)
}
