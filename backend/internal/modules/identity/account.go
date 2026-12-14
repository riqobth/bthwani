package identity

import (
	"errors"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Identity) respondAccountProfile(w http.ResponseWriter, r *http.Request, subject uuid.UUID) {
	row, err := a.queries.GetAccountProfile(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, httpapi.AccountProfile{
		PersonId:      row.PersonID,
		MerchantState: httpapi.AccountProfileMerchantState(row.MerchantState),
		CaptainState:  httpapi.AccountProfileCaptainState(row.CaptainState),
		IsOperator:    row.IsOperator,
	})
}

func (a Identity) GetMe(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.RequireSubject(w, r)
	if !ok {
		return
	}
	a.respondAccountProfile(w, r, subject)
}

func (a Identity) RegisterPerson(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.RequireSubject(w, r)
	if !ok {
		return
	}
	personID, err := a.queries.RegisterPerson(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if personID <= 0 {
		httpapi.WriteError(w, 403)
		return
	}
	a.respondAccountProfile(w, r, subject)
}

func (a Identity) ApplyMerchant(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.RequireSubject(w, r)
	if !ok {
		return
	}
	res, err := a.queries.ApplyMerchant(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if res <= 0 {
		httpapi.WriteError(w, 403)
		return
	}
	a.respondAccountProfile(w, r, subject)
}

func (a Identity) ApplyCaptain(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.RequireSubject(w, r)
	if !ok {
		return
	}
	res, err := a.queries.ApplyCaptain(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if res <= 0 {
		httpapi.WriteError(w, 403)
		return
	}
	a.respondAccountProfile(w, r, subject)
}
