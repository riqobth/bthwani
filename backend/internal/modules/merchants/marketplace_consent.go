package merchants

import (
	"errors"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Merchants) GetMarketplaceConsent(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	if _, ok = a.requireLinkedPersonID(w, r, subject); !ok {
		return
	}
	row, err := a.queries.GetMarketplaceConsent(r.Context(), merchantsqueries.GetMarketplaceConsentParams{
		ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id,
	})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var allowed *bool
	if row.MarketplaceConsent.Valid {
		allowed = &row.MarketplaceConsent.Bool
	}
	httpapi.WriteJSON(w, 200, httpapi.MarketplaceConsent{Allowed: allowed,
		Revision: strconv.FormatInt(row.ConsentRevision, 10)})
}

func (a Merchants) SaveMarketplaceConsent(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.SaveMarketplaceConsentParams) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 1024, []string{"allowed", "revision"}, nil)
	allowed, okA := fields["allowed"].(bool)
	raw, okR := fields["revision"].(string)
	revision, err := strconv.ParseInt(raw, 10, 64)
	if !ok || !okA || !okR || err != nil || revision < 1 || strconv.FormatInt(revision, 10) != raw {
		httpapi.WriteError(w, 400)
		return
	}
	if _, ok = a.requireLinkedPersonID(w, r, subject); !ok {
		return
	}
	next, err := a.queries.SetMarketplaceConsent(r.Context(), merchantsqueries.SetMarketplaceConsentParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Expected: revision, Allowed: allowed,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == 0:
		httpapi.WriteError(w, 404)
	case next < 0:
		httpapi.WriteError(w, 409)
	default:
		a.GetMarketplaceConsent(w, r, id)
	}
}
