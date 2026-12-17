package geography

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	geographyqueries "github.com/riqobth/bthwani/backend/internal/modules/geography/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func parseSafeIDField(v any) (int64, bool) {
	n, ok := v.(json.Number)
	if !ok {
		return 0, false
	}
	id, err := strconv.ParseInt(n.String(), 10, 64)
	if err != nil || strconv.FormatInt(id, 10) != n.String() || !httpapi.ValidSafeID(id) {
		return 0, false
	}
	return id, true
}

func customerAddressFromGet(v geographyqueries.GetCustomerAddressRow) httpapi.CustomerAddress {
	return httpapi.CustomerAddress{
		Id:                v.ID,
		Label:             v.Label,
		ServiceAreaId:     v.ServiceAreaID,
		CityId:            v.CityID,
		CountryCode:       v.CountryCode,
		CityName:          v.CityName,
		ServiceAreaName:   v.ServiceAreaName,
		ServiceAreaActive: v.ServiceAreaActive.Valid && v.ServiceAreaActive.Bool,
		Address:           v.Address,
		RecipientName:     v.RecipientName,
		IsDefault:         v.IsDefault,
		Revision:          strconv.FormatInt(v.Revision, 10),
	}
}

func customerAddressFromList(v geographyqueries.ListCustomerAddressesRow) httpapi.CustomerAddress {
	return httpapi.CustomerAddress{
		Id:                v.ID,
		Label:             v.Label,
		ServiceAreaId:     v.ServiceAreaID,
		CityId:            v.CityID,
		CountryCode:       v.CountryCode,
		CityName:          v.CityName,
		ServiceAreaName:   v.ServiceAreaName,
		ServiceAreaActive: v.ServiceAreaActive.Valid && v.ServiceAreaActive.Bool,
		Address:           v.Address,
		RecipientName:     v.RecipientName,
		IsDefault:         v.IsDefault,
		Revision:          strconv.FormatInt(v.Revision, 10),
	}
}

func decodeCreateCustomerAddress(body io.Reader) (httpapi.CreateCustomerAddressInput, bool) {
	var out httpapi.CreateCustomerAddressInput
	fields, ok := httpapi.DecodeObjectFields(body, 4096, "label", "serviceAreaId", "address", "recipientName", "isDefault")
	if !ok {
		return out, false
	}
	label, okL := fields["label"].(string)
	areaID, okA := parseSafeIDField(fields["serviceAreaId"])
	address, okAddr := fields["address"].(string)
	recipient, okR := fields["recipientName"].(string)
	isDefault, okD := fields["isDefault"].(bool)
	if !okL || !okA || !okAddr || !okR || !okD ||
		label == "" || !httpapi.ValidTextField(label, 60) ||
		address == "" || !httpapi.ValidTextField(address, 240) ||
		recipient == "" || !httpapi.ValidTextField(recipient, 100) {
		return out, false
	}
	return httpapi.CreateCustomerAddressInput{
		Label:         label,
		ServiceAreaId: areaID,
		Address:       address,
		RecipientName: recipient,
		IsDefault:     isDefault,
	}, true
}

func decodeUpdateCustomerAddress(body io.Reader) (httpapi.UpdateCustomerAddressInput, int64, bool) {
	var out httpapi.UpdateCustomerAddressInput
	fields, ok := httpapi.DecodeObjectFields(body, 4096, "label", "serviceAreaId", "address", "recipientName", "isDefault", "revision")
	if !ok {
		return out, 0, false
	}
	label, okL := fields["label"].(string)
	areaID, okA := parseSafeIDField(fields["serviceAreaId"])
	address, okAddr := fields["address"].(string)
	recipient, okR := fields["recipientName"].(string)
	isDefault, okD := fields["isDefault"].(bool)
	rev, okRev := parseRevision(fields["revision"])
	if !okL || !okA || !okAddr || !okR || !okD || !okRev ||
		label == "" || !httpapi.ValidTextField(label, 60) ||
		address == "" || !httpapi.ValidTextField(address, 240) ||
		recipient == "" || !httpapi.ValidTextField(recipient, 100) {
		return out, 0, false
	}
	return httpapi.UpdateCustomerAddressInput{
		Label:         label,
		ServiceAreaId: areaID,
		Address:       address,
		RecipientName: recipient,
		IsDefault:     isDefault,
		Revision:      strconv.FormatInt(rev, 10),
	}, rev, true
}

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
		out = append(out, customerAddressFromList(row))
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
	httpapi.WriteJSON(w, 201, customerAddressFromGet(row))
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
	input, expectedRev, ok := decodeUpdateCustomerAddress(r.Body)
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
	httpapi.WriteJSON(w, 200, customerAddressFromGet(row))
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
