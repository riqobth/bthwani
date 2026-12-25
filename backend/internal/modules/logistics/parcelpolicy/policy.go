// Package parcelpolicy exposes the Logistics-owned parcel policy.
// Publishing is an explicit Operator action. There is no default policy.
package parcelpolicy

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type QueryRower interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}

type Authorize func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)

type Policy struct {
	db                 QueryRower
	customer, operator Authorize
}

func New(db QueryRower, customer, operator Authorize) *Policy {
	return &Policy{db: db, customer: customer, operator: operator}
}

var itemTypes = map[string]bool{"documents": true, "food": true, "electronics": true, "clothing": true, "other": true}
var sizeClasses = map[string]bool{"small": true, "medium": true, "large": true, "oversized": true}
var returnReasons = map[string]bool{"recipient_unavailable": true, "invalid_address": true, "recipient_refused": true, "damaged": true, "other": true}

func choices(value any, allowed map[string]bool, allowEmpty bool) ([]string, bool) {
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

func (p *Policy) invoke(w http.ResponseWriter, r *http.Request, query string, args ...any) {
	var raw []byte
	if err := p.db.QueryRow(r.Context(), query, args...).Scan(&raw); err != nil {
		var pgerr *pgconn.PgError
		if errors.As(err, &pgerr) {
			switch pgerr.Code {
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

func (p *Policy) get(w http.ResponseWriter, r *http.Request, operator bool) {
	auth := p.customer
	if operator {
		auth = p.operator
	}
	subject, ok := auth(w, r)
	if !ok {
		return
	}
	p.invoke(w, r, "SELECT logistics.get_parcel_policy($1::uuid,$2::boolean)", pgtype.UUID{Bytes: subject, Valid: true}, operator)
}

func (p *Policy) GetCustomerParcelPolicy(w http.ResponseWriter, r *http.Request) { p.get(w, r, false) }
func (p *Policy) GetOperatorParcelPolicy(w http.ResponseWriter, r *http.Request) { p.get(w, r, true) }

func (p *Policy) PublishOperatorParcelPolicy(w http.ResponseWriter, r *http.Request) {
	subject, ok := p.operator(w, r)
	if !ok {
		return
	}
	if r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 8192, "requestId", "expectedVersion", "allowedItemTypes", "allowedSizeClasses", "maxWeightGrams", "returnReasons")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	key, ok := fields["requestId"].(string)
	id, err := uuid.Parse(key)
	if !ok || err != nil || id == uuid.Nil || id.String() != key {
		httpapi.WriteError(w, 400)
		return
	}
	version, vok := httpapi.ParseStrictInt64(fields["expectedVersion"], 0, 9007199254740990)
	weight, wok := httpapi.ParseStrictInt32(fields["maxWeightGrams"], 1, 500000)
	items, iok := choices(fields["allowedItemTypes"], itemTypes, false)
	sizes, sok := choices(fields["allowedSizeClasses"], sizeClasses, false)
	reasons, rok := choices(fields["returnReasons"], returnReasons, true)
	if !vok || !wok || !iok || !sok || !rok {
		httpapi.WriteError(w, 400)
		return
	}
	p.invoke(w, r, "SELECT logistics.publish_parcel_policy($1::uuid,$2::uuid,$3::bigint,$4::text[],$5::text[],$6::integer,$7::text[])",
		pgtype.UUID{Bytes: subject, Valid: true}, pgtype.UUID{Bytes: id, Valid: true}, version, items, sizes, weight, reasons)
}
