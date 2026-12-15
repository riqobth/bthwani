package fulfillment

import (
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	fulfillmentqueries "github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Fulfillment) ListStoreCaptains(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	owned, err := a.ownsStore(r.Context(), subject, id)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if !owned {
		httpapi.WriteError(w, 404)
		return
	}
	rows, err := a.queries.ListStoreCaptains(r.Context(), fulfillmentqueries.ListStoreCaptainsParams{
		ProviderSubject: subj,
		StoreID:         id,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.StoreCaptain, 0, len(rows))
	for _, v := range rows {
		out = append(out, httpapi.StoreCaptain{
			PersonId:      v.PersonID,
			Active:        v.Active,
			CaptainActive: v.CaptainActive,
		})
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Fulfillment) SetStoreCaptain(w http.ResponseWriter, r *http.Request, id int64, personId int64) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(personId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, ok := httpapi.DecodeSetCaptainStateInput(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	res, err := a.queries.SetStoreCaptain(r.Context(), fulfillmentqueries.SetStoreCaptainParams{
		Subject:       subj,
		TargetStore:   id,
		TargetCaptain: personId,
		IsActive:      input.Active,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case res == -3:
		httpapi.WriteError(w, 400)
	case res == 0 || res == -4:
		httpapi.WriteError(w, 404)
	case res < 0:
		httpapi.WriteError(w, 409)
	default:
		row, err := a.queries.GetStoreCaptain(r.Context(), fulfillmentqueries.GetStoreCaptainParams{
			ProviderSubject: subj,
			StoreID:         id,
			PersonID:        personId,
		})
		if errors.Is(err, pgx.ErrNoRows) {
			httpapi.WriteError(w, 404)
			return
		}
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, httpapi.StoreCaptain{
			PersonId:      row.PersonID,
			Active:        row.Active,
			CaptainActive: row.CaptainActive,
		})
	}
}
