package logistics

import (
	"encoding/json"
	"net/http"
	"regexp"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/logistics/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var parcelProofPattern = regexp.MustCompile(`^[0-9a-f]{8}$`)

func (a Logistics) ConfirmCustomerParcelDelivery(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 1024, "revision", "handoffCode")
	revision, valid := httpapi.ParseStrictInt64(fields["revision"], 1, 9007199254740991)
	proof, proofOK := fields["handoffCode"].(string)
	if !ok || !valid || !proofOK || !parcelProofPattern.MatchString(proof) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ConfirmCustomerParcelDelivery(r.Context(), queries.ConfirmCustomerParcelDeliveryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetID: id, ExpectedRevision: revision, Proof: proof,
	})
	if err != nil {
		switch httpapi.PGCode(err) {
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
	var rejected struct {
		ProofRejected bool `json:"proofRejected"`
	}
	if json.Unmarshal(raw, &rejected) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if rejected.ProofRejected {
		httpapi.WriteError(w, 400)
		return
	}
	var out httpapi.ParcelRequest
	if json.Unmarshal(raw, &out) != nil || out.Id != id || out.Status != "delivered" || out.Revision != revision+1 {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
