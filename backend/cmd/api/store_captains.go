package main

import (
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	fulfillmentqueries "github.com/riqobth/bthwani/backend/internal/modules/fulfillment/queries"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a api) ListStoreCaptains(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	if !validID(id) {
		reject(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	owned, err := a.merchantsQueries.IsStoreOwner(r.Context(), merchantsqueries.IsStoreOwnerParams{
		ProviderSubject: subj,
		StoreID:         id,
	})
	if err != nil {
		reject(w, 503)
		return
	}
	if !owned {
		reject(w, 404)
		return
	}
	rows, err := a.fulfillmentQueries.ListStoreCaptains(r.Context(), fulfillmentqueries.ListStoreCaptainsParams{
		ProviderSubject: subj,
		StoreID:         id,
	})
	if err != nil {
		reject(w, 503)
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
	respond(w, 200, out)
}

func (a api) SetStoreCaptain(w http.ResponseWriter, r *http.Request, id int64, personId int64) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	if !validID(id) || !validID(personId) || !validJSONContentType(r) {
		reject(w, 400)
		return
	}
	input, ok := decodeSetCaptainState(r.Body)
	if !ok {
		reject(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	res, err := a.fulfillmentQueries.SetStoreCaptain(r.Context(), fulfillmentqueries.SetStoreCaptainParams{
		Subject:       subj,
		TargetStore:   id,
		TargetCaptain: personId,
		IsActive:      input.Active,
	})
	switch {
	case err != nil:
		reject(w, 503)
	case res == -3:
		reject(w, 400)
	case res == 0 || res == -4:
		reject(w, 404)
	case res < 0:
		reject(w, 409)
	default:
		row, err := a.fulfillmentQueries.GetStoreCaptain(r.Context(), fulfillmentqueries.GetStoreCaptainParams{
			ProviderSubject: subj,
			StoreID:         id,
			PersonID:        personId,
		})
		if errors.Is(err, pgx.ErrNoRows) {
			reject(w, 404)
			return
		}
		if err != nil {
			reject(w, 503)
			return
		}
		respond(w, 200, httpapi.StoreCaptain{
			PersonId:      row.PersonID,
			Active:        row.Active,
			CaptainActive: row.CaptainActive,
		})
	}
}
