package main

import (
	"errors"
	"io"
	"mime"
	"net/http"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a api) requireOperator(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	subject, ok := a.subject(w, r)
	if !ok {
		return uuid.Nil, false
	}
	active, err := a.identityQueries.IsActiveOperator(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		reject(w, 503)
		return uuid.Nil, false
	}
	if !active {
		reject(w, 403)
		return uuid.Nil, false
	}
	return subject, true
}

func decodeReviewDecision(body io.Reader) (httpapi.StoreReviewDecision, int64, bool) {
	var out httpapi.StoreReviewDecision
	f, ok := stringFields(body, 4096, "decision", "revision", "note")
	if !ok {
		return out, 0, false
	}
	revision, err := strconv.ParseInt(f["revision"], 10, 64)
	decision := httpapi.StoreReviewDecisionDecision(f["decision"])
	note := f["note"]
	if err != nil || revision < 1 || strconv.FormatInt(revision, 10) != f["revision"] ||
		!decision.Valid() || !validField(note, 240) ||
		(decision == httpapi.ReturnToDraft && note == "") {
		return out, 0, false
	}
	return httpapi.StoreReviewDecision{
		Decision: decision,
		Revision: f["revision"],
		Note:     note,
	}, revision, true
}

func submissionFromSubmitted(v merchantsqueries.OperatorsSubmittedStore) httpapi.StoreSubmission {
	return httpapi.StoreSubmission{
		Id:         v.ID,
		Name:       v.Name,
		City:       v.City,
		Address:    v.Address,
		Activity:   v.Activity,
		Stage:      httpapi.StoreSubmissionStage(v.Stage),
		Revision:   strconv.FormatInt(v.Revision, 10),
		ReviewNote: v.ReviewNote,
	}
}

func submissionFromReviewable(v merchantsqueries.OperatorsReviewableStore) httpapi.StoreSubmission {
	return httpapi.StoreSubmission{
		Id:         v.ID,
		Name:       v.Name,
		City:       v.City,
		Address:    v.Address,
		Activity:   v.Activity,
		Stage:      httpapi.StoreSubmissionStage(v.Stage),
		Revision:   strconv.FormatInt(v.Revision, 10),
		ReviewNote: v.ReviewNote,
	}
}

func (a api) ListStoreSubmissions(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	rows, err := a.merchantsQueries.ListStoreSubmissions(r.Context())
	if err != nil {
		reject(w, 503)
		return
	}
	out := make([]httpapi.StoreSubmission, 0, len(rows))
	for _, v := range rows {
		out = append(out, submissionFromSubmitted(v))
	}
	respond(w, 200, out)
}

func (a api) DecideStoreSubmission(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	media, _, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if id < 1 || id > 9007199254740991 || err != nil || media != "application/json" || len(r.Header.Values("Content-Type")) != 1 {
		reject(w, 400)
		return
	}
	input, revision, ok := decodeReviewDecision(r.Body)
	if !ok {
		reject(w, 400)
		return
	}
	next, err := a.merchantsQueries.ReviewSubmission(r.Context(), merchantsqueries.ReviewSubmissionParams{
		OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true},
		Target:          id,
		Expected:        revision,
		Decision:        string(input.Decision),
		Note:            input.Note,
	})
	switch {
	case err != nil:
		reject(w, 503)
	case next == -2:
		reject(w, 403)
	case next == 0:
		reject(w, 404)
	case next < 0:
		reject(w, 409)
	default:
		row, err := a.merchantsQueries.GetReviewableStore(r.Context(), id)
		if errors.Is(err, pgx.ErrNoRows) {
			reject(w, 404)
			return
		}
		if err != nil {
			reject(w, 503)
			return
		}
		respond(w, 200, submissionFromReviewable(row))
	}
}

func (a api) ListPublishedStores(w http.ResponseWriter, r *http.Request) {
	rows, err := a.merchantsQueries.ListPublishedStores(r.Context())
	if err != nil {
		reject(w, 503)
		return
	}
	out := make([]httpapi.PublishedStore, 0, len(rows))
	for _, v := range rows {
		out = append(out, httpapi.PublishedStore{
			Id:       v.ID,
			Name:     v.Name,
			City:     v.City,
			Address:  v.Address,
			Activity: v.Activity,
		})
	}
	respond(w, 200, out)
}

func (a api) GetPublishedStore(w http.ResponseWriter, r *http.Request, id int64) {
	if id < 1 || id > 9007199254740991 {
		reject(w, 400)
		return
	}
	v, err := a.merchantsQueries.GetPublishedStore(r.Context(), id)
	if errors.Is(err, pgx.ErrNoRows) {
		reject(w, 404)
		return
	}
	if err != nil {
		reject(w, 503)
		return
	}
	respond(w, 200, httpapi.PublishedStore{
		Id:       v.ID,
		Name:     v.Name,
		City:     v.City,
		Address:  v.Address,
		Activity: v.Activity,
	})
}
