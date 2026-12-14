package main

import (
	"errors"
	"io"
	"net/http"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	identityqueries "github.com/riqobth/bthwani/backend/internal/modules/identity/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeSetMerchantState(body io.Reader) (httpapi.SetMerchantStateInput, bool) {
	var out httpapi.SetMerchantStateInput
	fields, ok := httpapi.DecodeObjectFields(body, 1024, "state")
	if !ok {
		return out, false
	}
	rawState, okS := fields["state"].(string)
	state := httpapi.SetMerchantStateInputState(rawState)
	if !okS || !state.Valid() {
		return out, false
	}
	return httpapi.SetMerchantStateInput{State: state}, true
}

func decodeSetCaptainState(body io.Reader) (httpapi.SetCaptainStateInput, bool) {
	var out httpapi.SetCaptainStateInput
	fields, ok := httpapi.DecodeObjectFields(body, 1024, "active")
	if !ok {
		return out, false
	}
	active, okA := fields["active"].(bool)
	if !okA {
		return out, false
	}
	return httpapi.SetCaptainStateInput{Active: active}, true
}

func merchantAccountFromRow(v identityqueries.OperatorsMerchantAccount) httpapi.MerchantAccount {
	return httpapi.MerchantAccount{
		Id:       v.ID,
		PersonId: v.PersonID,
		State:    httpapi.MerchantAccountState(v.State),
	}
}

func captainAccountFromRow(v identityqueries.OperatorsCaptainAccount) httpapi.CaptainAccount {
	return httpapi.CaptainAccount{
		PersonId: v.PersonID,
		Active:   v.Active,
	}
}

func (a api) ListOperatorMerchants(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	rows, err := a.identityQueries.ListOperatorMerchants(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.MerchantAccount, 0, len(rows))
	for _, v := range rows {
		out = append(out, merchantAccountFromRow(v))
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a api) SetMerchantState(w http.ResponseWriter, r *http.Request, personId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(personId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, ok := decodeSetMerchantState(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	res, err := a.identityQueries.SetMerchantState(r.Context(), identityqueries.SetMerchantStateParams{
		OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true},
		TargetPerson:    personId,
		NewState:        string(input.State),
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case res == -2:
		httpapi.WriteError(w, 403)
	case res == -3:
		httpapi.WriteError(w, 400)
	case res == 0:
		httpapi.WriteError(w, 404)
	default:
		row, err := a.identityQueries.GetOperatorMerchant(r.Context(), personId)
		if errors.Is(err, pgx.ErrNoRows) {
			httpapi.WriteError(w, 404)
			return
		}
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, merchantAccountFromRow(row))
	}
}

func (a api) ListOperatorCaptains(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	rows, err := a.identityQueries.ListOperatorCaptains(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.CaptainAccount, 0, len(rows))
	for _, v := range rows {
		out = append(out, captainAccountFromRow(v))
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a api) SetCaptainState(w http.ResponseWriter, r *http.Request, personId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(personId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, ok := decodeSetCaptainState(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	res, err := a.identityQueries.SetCaptainState(r.Context(), identityqueries.SetCaptainStateParams{
		OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true},
		TargetPerson:    personId,
		IsActive:        input.Active,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case res == -2:
		httpapi.WriteError(w, 403)
	case res == -3:
		httpapi.WriteError(w, 400)
	case res == 0:
		httpapi.WriteError(w, 404)
	default:
		row, err := a.identityQueries.GetOperatorCaptain(r.Context(), personId)
		if errors.Is(err, pgx.ErrNoRows) {
			httpapi.WriteError(w, 404)
			return
		}
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, captainAccountFromRow(row))
	}
}
