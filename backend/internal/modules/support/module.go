package support

import (
	"bytes"
	"encoding/json"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type guard func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
type Support struct {
	queries            *queries.Queries
	customer, operator guard
}

func New(db *pgxpool.Pool, customer, operator guard) *Support {
	return &Support{queries: queries.New(db), customer: customer, operator: operator}
}

func (s Support) subject(w http.ResponseWriter, r *http.Request, operator bool) (pgtype.UUID, bool) {
	g := s.customer
	if operator {
		g = s.operator
	}
	id, ok := g(w, r)
	return pgtype.UUID{Bytes: id, Valid: ok}, ok
}

func respond[T any](w http.ResponseWriter, raw []byte, err error, valid func(T) bool) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "403":
		httpapi.WriteError(w, 403)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var result T
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	if !json.Valid(raw) || decoder.Decode(&result) != nil || !valid(result) {
		httpapi.WriteError(w, 503)
		return
	}
	// Serialize the validated contract projection, never the raw database JSON.
	httpapi.WriteJSON(w, 200, result)
}

func cursor(r *http.Request, before *int64) (pgtype.Int8, bool) {
	if len(r.URL.Query()["before"]) > 1 || (before != nil && !httpapi.ValidSafeID(*before)) {
		return pgtype.Int8{}, false
	}
	if before == nil {
		return pgtype.Int8{}, true
	}
	return pgtype.Int8{Int64: *before, Valid: true}, true
}

func requestKey(s string) (pgtype.UUID, bool) {
	k, valid := httpapi.ParseCanonicalUUID(s)
	if !valid {
		return pgtype.UUID{}, false
	}
	return pgtype.UUID{Bytes: k, Valid: true}, true
}
