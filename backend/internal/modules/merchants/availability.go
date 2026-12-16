package merchants

import (
	"errors"
	"io"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeSetStoreAvailability(body io.Reader) (httpapi.SetStoreAvailabilityInput, int64, bool) {
	var out httpapi.SetStoreAvailabilityInput
	fields, ok := httpapi.DecodeObjectFields(body, 4096, "acceptingOrders", "pauseReason", "revision")
	if !ok {
		return out, 0, false
	}
	accepting, okA := fields["acceptingOrders"].(bool)
	reason, okP := fields["pauseReason"].(string)
	revStr, okR := fields["revision"].(string)
	revision, err := strconv.ParseInt(revStr, 10, 64)
	if !okA || !okP || !okR || err != nil || revision < 1 || strconv.FormatInt(revision, 10) != revStr ||
		!httpapi.ValidTextField(reason, 200) || (accepting && reason != "") {
		return out, 0, false
	}
	return httpapi.SetStoreAvailabilityInput{
		AcceptingOrders: accepting,
		PauseReason:     reason,
		Revision:        revStr,
	}, revision, true
}

func (a Merchants) GetStoreAvailability(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	if _, linked := a.requireLinkedPersonID(w, r, subject); !linked {
		return
	}
	row, err := a.queries.GetOwnerAvailability(r.Context(), merchantsqueries.GetOwnerAvailabilityParams{
		ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true},
		StoreID:         id,
	})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, httpapi.StoreAvailability{
		AcceptingOrders: row.AcceptingOrders,
		PauseReason:     row.PauseReason,
		Revision:        strconv.FormatInt(row.Revision, 10),
	})
}

func (a Merchants) SetStoreAvailability(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, expected, ok := decodeSetStoreAvailability(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	if _, linked := a.requireLinkedPersonID(w, r, subject); !linked {
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	next, err := a.queries.SetStoreAvailability(r.Context(), merchantsqueries.SetStoreAvailabilityParams{
		Subject:   subj,
		Target:    id,
		Expected:  expected,
		Accepting: input.AcceptingOrders,
		Reason:    input.PauseReason,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == -3:
		httpapi.WriteError(w, 400)
	case next == -2:
		httpapi.WriteError(w, 403)
	case next == 0:
		httpapi.WriteError(w, 404)
	case next < 0:
		httpapi.WriteError(w, 409)
	default:
		row, err := a.queries.GetOwnerAvailability(r.Context(), merchantsqueries.GetOwnerAvailabilityParams{
			ProviderSubject: subj,
			StoreID:         id,
		})
		if errors.Is(err, pgx.ErrNoRows) {
			httpapi.WriteError(w, 404)
			return
		}
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, httpapi.StoreAvailability{
			AcceptingOrders: row.AcceptingOrders,
			PauseReason:     row.PauseReason,
			Revision:        strconv.FormatInt(row.Revision, 10),
		})
	}
}
