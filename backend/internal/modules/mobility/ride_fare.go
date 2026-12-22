package mobility

import (
	"encoding/json"
	"math"
	"net/http"
	"regexp"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/mobility/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var fareCurrencyPattern = regexp.MustCompile(`^[A-Z]{3}$`)

func writeRideFareResult(w http.ResponseWriter, raw []byte, err error, id int64) {
	if err != nil {
		switch ridePgCode(err) {
		case "40001":
			httpapi.WriteError(w, 409)
		case "22023":
			httpapi.WriteError(w, 400)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var out httpapi.Ride
	if json.Unmarshal(raw, &out) != nil || out.Id != id {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Mobility) ApproveCustomerRideFare(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 1024, "revision")
	revision, valid := httpapi.ParseStrictInt64(fields["revision"], 1, math.MaxInt64-1)
	if !ok || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ApproveCustomerRideFare(r.Context(), queries.ApproveCustomerRideFareParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetID: id, ExpectedRevision: revision})
	writeRideFareResult(w, raw, err, id)
}

func (a Mobility) QuoteOperatorRide(w http.ResponseWriter, r *http.Request, id int64) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 1024, "revision", "fareMinor", "fareCurrency")
	revision, validRevision := httpapi.ParseStrictInt64(fields["revision"], 1, 9007199254740991)
	amount, validAmount := httpapi.ParseStrictInt64(fields["fareMinor"], 0, 9007199254740991)
	currency, validCurrency := fields["fareCurrency"].(string)
	if !ok || !validRevision || !validAmount || !validCurrency || !fareCurrencyPattern.MatchString(currency) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.QuoteOperatorRide(r.Context(), queries.QuoteOperatorRideParams{
		TargetID: id, ExpectedRevision: revision, Amount: amount, Currency: currency})
	writeRideFareResult(w, raw, err, id)
}
