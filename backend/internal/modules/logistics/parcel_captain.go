package logistics

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/logistics/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Logistics) ListCaptainParcels(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.CaptainListParcels(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 403)
		return
	}
	var rows []httpapi.CaptainParcel
	if json.Unmarshal(raw, &rows) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, rows)
}

func (a Logistics) TransitionCaptainParcel(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.TransitionCaptainParcelInput
	if !decodeParcelBody(w, r, &body) {
		return
	}
	if body.Revision < 1 || !body.Action.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	hasVehicle := body.VehicleId != nil || body.SelectionRevision != nil || body.IdentityRevision != nil
	var raw []byte
	var err error
	if hasVehicle {
		if body.VehicleId == nil || body.SelectionRevision == nil || body.IdentityRevision == nil ||
			!httpapi.ValidSafeID(*body.VehicleId) || !httpapi.ValidSafeID(*body.SelectionRevision) || !httpapi.ValidSafeID(*body.IdentityRevision) {
			httpapi.WriteError(w, 400)
			return
		}
		raw, err = a.queries.CaptainTransitionParcelWithVehicle(r.Context(), queries.CaptainTransitionParcelWithVehicleParams{
			Subject:           pgtype.UUID{Bytes: subject, Valid: true},
			TargetID:          id,
			ExpectedRevision:  body.Revision,
			Action:            string(body.Action),
			VehicleID:         pgtype.Int8{Int64: *body.VehicleId, Valid: true},
			SelectionRevision: pgtype.Int8{Int64: *body.SelectionRevision, Valid: true},
			IdentityRevision:  pgtype.Int8{Int64: *body.IdentityRevision, Valid: true},
		})
	} else {
		raw, err = a.queries.CaptainTransitionParcel(r.Context(), queries.CaptainTransitionParcelParams{
			Subject:          pgtype.UUID{Bytes: subject, Valid: true},
			TargetID:         id,
			ExpectedRevision: body.Revision,
			Action:           string(body.Action),
		})
	}
	if err != nil {
		switch httpapi.PGCode(err) {
		case "42501":
			httpapi.WriteError(w, 403)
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
	var updated httpapi.CaptainAssignedParcel
	if json.Unmarshal(raw, &updated) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, updated)
}
