package geography

import (
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	geographyqueries "github.com/riqobth/bthwani/backend/internal/modules/geography/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func writeAddressMutationError(w http.ResponseWriter, code int64) {
	switch code {
	case 0:
		httpapi.WriteError(w, 404)
	case -2:
		httpapi.WriteError(w, 400)
	case -4:
		httpapi.WriteError(w, 403)
	default:
		httpapi.WriteError(w, 409)
	}
}

func (g Geography) ListCustomerAddresses(w http.ResponseWriter, r *http.Request) {
	subject, ok := g.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	rows, err := g.queries.ListCustomerAddresses(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.CustomerAddress, 0, len(rows))
	for _, row := range rows {
		out = append(out, customerAddress(geographyqueries.GetCustomerAddressRow(row)))
	}
	httpapi.WriteJSON(w, 200, out)
}

func (g Geography) CreateCustomerAddress(w http.ResponseWriter, r *http.Request) {
	subject, ok := g.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, ok := decodeCreateCustomerAddress(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	tx, err := g.db.Begin(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	defer func() { _ = tx.Rollback(r.Context()) }()
	q := g.queries.WithTx(tx)
	id, err := q.CreateCustomerAddress(r.Context(), geographyqueries.CreateCustomerAddressParams{
		Subject:       subj,
		Label:         input.Label,
		ServiceAreaID: input.ServiceAreaId,
		Address:       input.Address,
		RecipientName: input.RecipientName,
		IsDefault:     input.IsDefault,
		Latitude:      pinCoordinate(input.Latitude), Longitude: pinCoordinate(input.Longitude),
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if id <= 0 {
		writeAddressMutationError(w, id)
		return
	}
	row, err := q.GetCustomerAddress(r.Context(), geographyqueries.GetCustomerAddressParams{
		Subject: subj,
		ID:      id,
	})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil || tx.Commit(r.Context()) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 201, customerAddress(row))
}

func (g Geography) UpdateCustomerAddress(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := g.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, expectedRev, pinProvided, ok := decodeUpdateCustomerAddress(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	tx, err := g.db.Begin(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	defer func() { _ = tx.Rollback(r.Context()) }()
	q := g.queries.WithTx(tx)
	nextRev, err := q.UpdateCustomerAddress(r.Context(), geographyqueries.UpdateCustomerAddressParams{
		Subject:          subj,
		ID:               id,
		ExpectedRevision: expectedRev,
		Label:            input.Label,
		ServiceAreaID:    input.ServiceAreaId,
		Address:          input.Address,
		RecipientName:    input.RecipientName,
		IsDefault:        input.IsDefault,
		PinProvided:      pinProvided, Latitude: pinCoordinate(input.Latitude), Longitude: pinCoordinate(input.Longitude),
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if nextRev <= 0 {
		writeAddressMutationError(w, nextRev)
		return
	}
	row, err := q.GetCustomerAddress(r.Context(), geographyqueries.GetCustomerAddressParams{
		Subject: subj,
		ID:      id,
	})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil || tx.Commit(r.Context()) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, customerAddress(row))
}

func (g Geography) DeleteCustomerAddress(w http.ResponseWriter, r *http.Request, id int64, params httpapi.DeleteCustomerAddressParams) {
	subject, ok := g.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	expectedRev, okRev := parseRevision(params.Revision)
	if !httpapi.ValidSafeID(id) || !okRev {
		httpapi.WriteError(w, 400)
		return
	}
	res, err := g.queries.DeleteCustomerAddress(r.Context(), geographyqueries.DeleteCustomerAddressParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		ID:               id,
		ExpectedRevision: expectedRev,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if res <= 0 {
		writeAddressMutationError(w, res)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
