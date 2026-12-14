package main

import (
	"errors"
	"io"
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
		httpapi.WriteError(w, 503)
		return uuid.Nil, false
	}
	if !active {
		httpapi.WriteError(w, 403)
		return uuid.Nil, false
	}
	return subject, true
}

func decodeReviewDecision(body io.Reader) (httpapi.StoreReviewDecision, int64, bool) {
	var out httpapi.StoreReviewDecision
	f, ok := httpapi.DecodeStringFields(body, 4096, "decision", "revision", "note")
	if !ok {
		return out, 0, false
	}
	revision, err := strconv.ParseInt(f["revision"], 10, 64)
	decision := httpapi.StoreReviewDecisionDecision(f["decision"])
	note := f["note"]
	if err != nil || revision < 1 || strconv.FormatInt(revision, 10) != f["revision"] ||
		!decision.Valid() || !httpapi.ValidTextField(note, 240) ||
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
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.StoreSubmission, 0, len(rows))
	for _, v := range rows {
		out = append(out, submissionFromSubmitted(v))
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a api) DecideStoreSubmission(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, revision, ok := decodeReviewDecision(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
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
		httpapi.WriteError(w, 503)
	case next == -2:
		httpapi.WriteError(w, 403)
	case next == 0:
		httpapi.WriteError(w, 404)
	case next < 0:
		httpapi.WriteError(w, 409)
	default:
		row, err := a.merchantsQueries.GetReviewableStore(r.Context(), id)
		if errors.Is(err, pgx.ErrNoRows) {
			httpapi.WriteError(w, 404)
			return
		}
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, submissionFromReviewable(row))
	}
}

func (a api) ListPublishedStores(w http.ResponseWriter, r *http.Request) {
	rows, err := a.merchantsQueries.ListPublishedStores(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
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
	httpapi.WriteJSON(w, 200, out)
}

func (a api) GetPublishedStore(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	v, err := a.merchantsQueries.GetPublishedStore(r.Context(), id)
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, httpapi.PublishedStore{
		Id:       v.ID,
		Name:     v.Name,
		City:     v.City,
		Address:  v.Address,
		Activity: v.Activity,
	})
}
