package identity

import (
	"encoding/json"
	"io"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/identity/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Identity) ListStoreStaff(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.RequireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ListStoreStaff(r.Context(), queries.ListStoreStaffParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore: id,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var rows []httpapi.StoreStaffGrant
	if json.Unmarshal(raw, &rows) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, rows)
}

func decodeGrantStoreStaff(r io.Reader) (httpapi.GrantStoreStaffInput, bool) {
	var body struct {
		httpapi.GrantStoreStaffInput
		ExpectedRevision *int64 `json:"expectedRevision"`
	}
	dec := json.NewDecoder(r)
	dec.DisallowUnknownFields()
	if dec.Decode(&body) != nil || dec.Decode(&struct{}{}) != io.EOF ||
		!httpapi.ValidSafeID(body.PersonId) || !body.Role.Valid() || body.ExpectedRevision == nil ||
		*body.ExpectedRevision < 0 || *body.ExpectedRevision > 9007199254740991 {
		return httpapi.GrantStoreStaffInput{}, false
	}
	body.GrantStoreStaffInput.ExpectedRevision = *body.ExpectedRevision
	return body.GrantStoreStaffInput, true
}

func (a Identity) GrantStoreStaff(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.RequireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	if r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := decodeGrantStoreStaff(http.MaxBytesReader(w, r.Body, 4<<10))
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GrantStoreStaff(r.Context(), queries.GrantStoreStaffParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore:      id,
		StaffPersonID:    body.PersonId,
		StaffRole:        string(body.Role),
		ExpectedRevision: body.ExpectedRevision,
	})
	if err != nil {
		if httpapi.PGCode(err) == "40001" {
			httpapi.WriteError(w, 409)
			return
		}
		if httpapi.PGCode(err) == "22023" {
			httpapi.WriteError(w, 400)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var grant httpapi.StoreStaffGrant
	if json.Unmarshal(raw, &grant) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, grant)
}

func (a Identity) RevokeStoreStaff(w http.ResponseWriter, r *http.Request, id int64, personId int64) {
	subject, ok := a.RequireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(personId) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.RevokeStoreStaffInput
	if r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4<<10))
	dec.DisallowUnknownFields()
	if dec.Decode(&body) != nil || !httpapi.ValidSafeID(body.Revision) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.RevokeStoreStaff(r.Context(), queries.RevokeStoreStaffParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore:      id,
		StaffPersonID:    personId,
		ExpectedRevision: body.Revision,
	})
	if err != nil {
		if httpapi.PGCode(err) == "40001" {
			httpapi.WriteError(w, 409)
			return
		}
		if httpapi.PGCode(err) == "22023" {
			httpapi.WriteError(w, 400)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var grant httpapi.StoreStaffGrant
	if json.Unmarshal(raw, &grant) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, grant)
}
