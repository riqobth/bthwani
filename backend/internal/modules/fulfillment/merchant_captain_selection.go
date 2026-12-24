package fulfillment

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func writeCaptainOfferError(w http.ResponseWriter, err error) {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "40001" {
		httpapi.WriteError(w, 409)
		return
	}
	httpapi.WriteError(w, 503)
}

func (a Fulfillment) ListStoreBthwaniCandidates(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ListStoreBthwaniCandidates(r.Context(), queries.ListStoreBthwaniCandidatesParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore: id,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 403)
		return
	}
	var candidates []httpapi.StoreBthwaniCaptainCandidate
	if json.Unmarshal(raw, &candidates) != nil || candidates == nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, candidates)
}

func (a Fulfillment) OfferOrderToBthwaniCaptain(w http.ResponseWriter, r *http.Request, id int64, orderId int64) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(orderId) || r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.OfferOrderCaptainInput
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024))
	dec.DisallowUnknownFields()
	if dec.Decode(&body) != nil || dec.Decode(&struct{}{}) != io.EOF ||
		!httpapi.ValidSafeID(body.Revision) || !httpapi.ValidSafeID(body.CaptainPersonId) {
		httpapi.WriteError(w, 400)
		return
	}
	rev, err := a.queries.OfferToBthwaniCaptain(r.Context(), queries.OfferToBthwaniCaptainParams{
		Subject:         pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore:     id,
		TargetOrder:     orderId,
		Expected:        body.Revision,
		SelectedCaptain: body.CaptainPersonId,
	})
	if err != nil {
		writeCaptainOfferError(w, err)
		return
	}
	switch rev {
	case 0:
		httpapi.WriteError(w, 403)
	case -1:
		httpapi.WriteError(w, 409)
	default:
		httpapi.WriteJSON(w, 200, httpapi.OrderRevisionReceipt{Revision: rev})
	}
}

func (a Fulfillment) ReofferOrderAutomatic(w http.ResponseWriter, r *http.Request, id int64, orderId int64) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(orderId) || r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.ReofferOrderAutomaticInput
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024))
	dec.DisallowUnknownFields()
	if dec.Decode(&body) != nil || dec.Decode(&struct{}{}) != io.EOF ||
		!httpapi.ValidSafeID(body.Revision) {
		httpapi.WriteError(w, 400)
		return
	}
	rev, err := a.queries.ReofferAutomatic(r.Context(), queries.ReofferAutomaticParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore: id,
		TargetOrder: orderId,
		Expected:    body.Revision,
	})
	if err != nil {
		writeCaptainOfferError(w, err)
		return
	}
	switch rev {
	case 0:
		httpapi.WriteError(w, 403)
	case -1:
		httpapi.WriteError(w, 409)
	default:
		httpapi.WriteJSON(w, 200, httpapi.OrderRevisionReceipt{Revision: rev})
	}
}
