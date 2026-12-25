package services

import (
	"encoding/json"
	"errors"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// The execution receipt is independent of generated API types so that the
// adapter can be verified before the contract generator is updated.
type executionReceipt struct {
	Request struct {
		ID                    int64      `json:"id"`
		Revision              int64      `json:"revision"`
		Status                string     `json:"status"`
		AcceptedQuoteRevision *int64     `json:"acceptedQuoteRevision"`
		AcceptedAt            *time.Time `json:"acceptedAt"`
		Quote                 *struct {
			Revision int64 `json:"revision"`
		} `json:"quote"`
		ExecutionStartedAt   *time.Time `json:"executionStartedAt"`
		ExecutionCompletedAt *time.Time `json:"executionCompletedAt"`
	} `json:"request"`
	Event struct {
		Action                string    `json:"action"`
		Revision              int64     `json:"revision"`
		AcceptedQuoteRevision int64     `json:"acceptedQuoteRevision"`
		OccurredAt            time.Time `json:"occurredAt"`
	} `json:"event"`
}

func validExecutionReceipt(raw []byte, id, revision int64, action string) bool {
	var receipt executionReceipt
	if json.Unmarshal(raw, &receipt) != nil {
		return false
	}
	r, e := receipt.Request, receipt.Event
	if r.ID != id || r.Revision < revision+1 || r.Revision > maxSafe ||
		r.AcceptedQuoteRevision == nil || *r.AcceptedQuoteRevision < 1 ||
		r.AcceptedAt == nil || r.AcceptedAt.IsZero() ||
		r.Quote == nil || r.Quote.Revision != *r.AcceptedQuoteRevision ||
		r.ExecutionStartedAt == nil || r.ExecutionStartedAt.IsZero() ||
		e.Action != action || e.Revision != revision+1 || e.AcceptedQuoteRevision != *r.AcceptedQuoteRevision ||
		e.OccurredAt.IsZero() {
		return false
	}
	switch action {
	case "start":
		return (r.Status == "in_progress" && r.Revision == e.Revision && r.ExecutionCompletedAt == nil ||
			r.Status == "completed" && r.Revision == e.Revision+1 && r.ExecutionCompletedAt != nil && !r.ExecutionCompletedAt.IsZero()) &&
			r.ExecutionStartedAt.Equal(e.OccurredAt)
	case "complete":
		return r.Status == "completed" && r.Revision == e.Revision && r.ExecutionCompletedAt != nil &&
			r.ExecutionCompletedAt.Equal(e.OccurredAt)
	default:
		return false
	}
}

// RecordOperatorServiceExecution records one authorized, revision-bound
// execution event. Retries must retain the original command identity.
func (a *Services) RecordOperatorServiceExecution(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.operator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := fields(w, r, []string{"commandId", "revision", "action"}, nil, nil, 1024)
	if !ok {
		return
	}
	command, keyOK := key(f["commandId"])
	revision, revisionOK := httpapi.ParseStrictInt64(f["revision"], 1, maxSafe-1)
	action, actionOK := f["action"].(string)
	if !keyOK || !revisionOK || !actionOK || (action != "start" && action != "complete") {
		httpapi.WriteError(w, 400)
		return
	}
	var raw []byte
	err := a.db.QueryRow(r.Context(), "SELECT logistics.record_service_execution($1::uuid,$2::bigint,$3::bigint,$4::uuid,$5::text)",
		subjectID(subject), id, revision, command, action).Scan(&raw)
	if err != nil {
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
	if raw == nil || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	if !validExecutionReceipt(raw, id, revision, action) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}
