package logistics

import (
	"encoding/json"
	"math"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/logistics/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Logistics) ApproveCustomerParcelQuote(w http.ResponseWriter, r *http.Request, id int64) {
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
	raw, err := a.queries.ApproveCustomerParcelQuote(r.Context(), queries.ApproveCustomerParcelQuoteParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetID: id, ExpectedRevision: revision})
	if err != nil {
		switch httpapi.PGCode(err) {
		case "40001", "PT409":
			httpapi.WriteError(w, 409)
		case "PT402":
			httpapi.WriteJSON(w, 402, httpapi.Error{Code: httpapi.ErrorCodeInsufficientWalletBalance})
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
	var out httpapi.ParcelRequest
	if json.Unmarshal(raw, &out) != nil || out.Id != id || out.QuoteApproved == nil || !*out.QuoteApproved || out.Revision <= revision {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
