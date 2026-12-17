package merchants

import (
	"encoding/json"
	"io"
	"math"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Merchants) branchSubject(w http.ResponseWriter, r *http.Request, id int64) (uuid.UUID, bool) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return uuid.Nil, false
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return uuid.Nil, false
	}
	_, ok = a.requireLinkedPersonID(w, r, subject)
	return subject, ok
}

func (a Merchants) ListStoreBranches(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.branchSubject(w, r, id)
	if !ok {
		return
	}
	raw, err := a.queries.ListStoreBranches(r.Context(), queries.ListStoreBranchesParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var rows []httpapi.StoreBranch
	if json.Unmarshal(raw, &rows) != nil || rows == nil || len(rows) > 30 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, row := range rows {
		if row.StoreId != id || row.Id == uuid.Nil {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, rows)
}

func decodeBranch(body io.Reader) (httpapi.StoreBranchInput, int64, bool) {
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(body, 4096, []string{"name", "address", "serviceAreaId", "enabled", "revision"}, []string{"pickupPublic"})
	if !ok {
		return httpapi.StoreBranchInput{}, 0, false
	}
	name, nameOK := fields["name"].(string)
	street, streetOK := fields["address"].(string)
	enabled, enabledOK := fields["enabled"].(bool)
	var pickup *bool
	if value, has := fields["pickupPublic"]; has {
		flag, valid := value.(bool)
		if !valid {
			return httpapi.StoreBranchInput{}, 0, false
		}
		pickup = &flag
	}

	revision, _ := fields["revision"].(string)
	expected, revOK := httpapi.ParseStrictInt64(json.Number(revision), 0, math.MaxInt64)
	area, areaOK := httpapi.ParseStrictInt64(fields["serviceAreaId"], 1, 9007199254740991)
	return httpapi.StoreBranchInput{Name: name, Address: street, Enabled: enabled, PickupPublic: pickup, Revision: revision, ServiceAreaId: area}, expected,
		nameOK && name != "" && httpapi.ValidTextField(name, 100) && streetOK && street != "" && httpapi.ValidTextField(street, 240) && enabledOK && revOK && areaOK
}

func (a Merchants) SaveStoreBranch(w http.ResponseWriter, r *http.Request, id int64, branchID uuid.UUID) {
	subject, ok := a.branchSubject(w, r, id)
	if !ok {
		return
	}
	if branchID == uuid.Nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	body, expected, ok := decodeBranch(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	var pickup pgtype.Bool
	if body.PickupPublic != nil {
		pickup = pgtype.Bool{Bool: *body.PickupPublic, Valid: true}
	}
	raw, err := a.queries.SaveStoreBranch(r.Context(), queries.SaveStoreBranchParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, BranchID: pgtype.UUID{Bytes: branchID, Valid: true},
		Expected: expected, BranchName: body.Name, Street: body.Address, Area: body.ServiceAreaId, Enabled: body.Enabled, PickupPublic: pickup,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var row httpapi.StoreBranch
	if json.Unmarshal(raw, &row) != nil || row.StoreId != id || row.Id != branchID {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, row)
}
