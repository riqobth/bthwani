package fulfillment

import (
	"encoding/json"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func parseOptionalDate(raw *string) (pgtype.Date, bool) {
	if raw == nil {
		return pgtype.Date{Valid: false}, true
	}
	trimmed := strings.TrimSpace(*raw)
	if trimmed == "" {
		return pgtype.Date{Valid: false}, true
	}
	t, err := time.Parse("2006-01-02", trimmed)
	if err != nil {
		return pgtype.Date{}, false
	}
	return pgtype.Date{Time: t, Valid: true}, true
}

func (a Fulfillment) ListCaptainVehicleDocuments(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.ListCaptainVehicleDocuments(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var docs []httpapi.CaptainVehicleDocument
	if json.Unmarshal(raw, &docs) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, docs)
}

func (a Fulfillment) UpsertCaptainVehicleDocument(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.UpsertCaptainVehicleDocumentInput
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4<<10))
	dec.DisallowUnknownFields()
	if dec.Decode(&body) != nil || !body.DocType.Valid() || body.Revision < 0 {
		httpapi.WriteError(w, 400)
		return
	}
	number := strings.TrimSpace(body.DocumentNumber)
	if number == "" || len([]rune(number)) > 64 {
		httpapi.WriteError(w, 400)
		return
	}
	expires, okDate := parseOptionalDate(body.ExpiresOn)
	if !okDate {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.UpsertCaptainVehicleDocument(r.Context(), queries.UpsertCaptainVehicleDocumentParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		DocType:          string(body.DocType),
		DocumentNumber:   number,
		ExpiresOn:        expires,
		ExpectedRevision: body.Revision,
	})
	if err != nil {
		switch httpapi.PGCode(err) {
		case "22023":
			httpapi.WriteError(w, 400)
		case "40001":
			httpapi.WriteError(w, 409)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var doc httpapi.CaptainVehicleDocument
	if json.Unmarshal(raw, &doc) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, doc)
}

func (a Fulfillment) ListOperatorVehicleDocuments(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	raw, err := a.queries.OperatorListVehicleDocuments(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var docs []httpapi.CaptainVehicleDocument
	if json.Unmarshal(raw, &docs) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, docs)
}

func (a Fulfillment) ListOperatorVehicleDocumentContexts(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	raw, err := a.queries.OperatorVehicleDocumentContexts(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var contexts []httpapi.OperatorVehicleDocumentContext
	if json.Unmarshal(raw, &contexts) != nil || contexts == nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, contexts)
}

func (a Fulfillment) ReviewOperatorVehicleDocument(w http.ResponseWriter, r *http.Request, personId int64) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	if !httpapi.ValidSafeID(personId) || r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.ReviewCaptainVehicleDocumentInput
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4<<10))
	dec.DisallowUnknownFields()
	if dec.Decode(&body) != nil || !body.DocType.Valid() || !body.State.Valid() || body.Revision < 1 {
		httpapi.WriteError(w, 400)
		return
	}
	note := ""
	if body.Note != nil {
		note = strings.TrimSpace(*body.Note)
	}
	if body.State == httpapi.ReviewCaptainVehicleDocumentInputStateRejected && note == "" {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorReviewVehicleDocument(r.Context(), queries.OperatorReviewVehicleDocumentParams{
		TargetCaptain:    personId,
		DocType:          string(body.DocType),
		ExpectedRevision: body.Revision,
		NextState:        string(body.State),
		Note:             note,
	})
	if err != nil {
		switch httpapi.PGCode(err) {
		case "22023":
			httpapi.WriteError(w, 400)
		case "40001":
			httpapi.WriteError(w, 409)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var doc httpapi.CaptainVehicleDocument
	if json.Unmarshal(raw, &doc) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, doc)
}
