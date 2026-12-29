package identity

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	openapi_types "github.com/oapi-codegen/runtime/types"
	"github.com/riqobth/bthwani/backend/internal/modules/identity/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func staffResult(w http.ResponseWriter, raw []byte, err error) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		switch httpapi.PGCode(err) {
		case "22023", "22P02", "22003":
			httpapi.WriteError(w, 400)
			return
		case "40001":
			httpapi.WriteError(w, 409)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "", "null":
		httpapi.WriteError(w, 404)
		return
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	if !json.Valid(raw) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}
func (a Identity) staffRead(w http.ResponseWriter, r *http.Request, operation string, id int64) {
	subject, ok := a.RequireLinkedSubject(w, r)
	if !ok {
		return
	}
	if len(r.URL.Query()) != 0 || (id != 0 && !httpapi.ValidSafeID(id)) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StaffRead(r.Context(), queries.StaffReadParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Operation: operation, TargetStore: pgtype.Int8{Int64: id, Valid: id != 0}})
	staffResult(w, raw, err)
}
func (a Identity) ListStaffInvitations(w http.ResponseWriter, r *http.Request, id int64) {
	a.staffRead(w, r, "owner-list", id)
}
func (a Identity) GetStoreStaffInvitationPolicy(w http.ResponseWriter, r *http.Request, id int64) {
	a.staffRead(w, r, "owner-policy", id)
}
func (a Identity) ListMyStaffInvitations(w http.ResponseWriter, r *http.Request) {
	a.staffRead(w, r, "my-list", 0)
}
func (a Identity) ListStaffWorkspaces(w http.ResponseWriter, r *http.Request) {
	a.staffRead(w, r, "workspaces", 0)
}
func (a Identity) GetOperatorStaffPolicy(w http.ResponseWriter, r *http.Request) {
	a.staffRead(w, r, "operator-policy", 0)
}

func staffBody(r *http.Request, operation string) ([]byte, bool) {
	if r.Body == nil || !httpapi.ValidJSONContentType(r) || len(r.URL.Query()) != 0 {
		return nil, false
	}
	names := map[string][]string{
		"issue":   {"requestId", "recipientCode", "role", "invitationSeconds", "accessSeconds"},
		"revoke":  {"requestId", "expectedRevision"},
		"decide":  {"requestId", "expectedRevision", "accept"},
		"publish": {"requestId", "expectedVersion", "roles", "maximumInvitationSeconds", "maximumAccessSeconds"},
	}[operation]
	if names == nil {
		return nil, false
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, names...)
	if !ok {
		return nil, false
	}
	if _, ok = httpapi.ParseCanonicalUUID(fields["requestId"]); !ok {
		return nil, false
	}
	for _, name := range names {
		switch name {
		case "requestId":
		case "recipientCode":
			if _, ok := httpapi.ParseCanonicalUUID(fields[name]); !ok {
				return nil, false
			}
		case "role":
			role, ok := fields[name].(string)
			if !ok || (role != "manager" && role != "orders" && role != "catalog") {
				return nil, false
			}
		case "roles":
			list, ok := fields[name].([]any)
			if !ok || len(list) > 3 {
				return nil, false
			}
			seen := map[string]bool{}
			for _, v := range list {
				role, ok := v.(string)
				if !ok || seen[role] || (role != "manager" && role != "orders" && role != "catalog") {
					return nil, false
				}
				seen[role] = true
			}
		case "accept":
			if _, ok := fields[name].(bool); !ok {
				return nil, false
			}
		default:
			min := int64(1)
			if operation == "publish" {
				min = 0
			}
			if _, ok := httpapi.ParseStrictInt64(fields[name], min, 9007199254740991); !ok {
				return nil, false
			}
		}
	}
	raw, err := json.Marshal(fields)
	return raw, err == nil
}
func (a Identity) staffRequest(w http.ResponseWriter, r *http.Request, operation string, id int64, invitation openapi_types.UUID, hasInvitation bool) {
	subject, ok := a.RequireLinkedSubject(w, r)
	if !ok {
		return
	}
	if (id != 0 && !httpapi.ValidSafeID(id)) || (hasInvitation && invitation == [16]byte{}) {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := staffBody(r, operation)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StaffRequest(r.Context(), queries.StaffRequestParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Operation: operation, TargetStore: pgtype.Int8{Int64: id, Valid: id != 0},
		Invitation: pgtype.UUID{Bytes: invitation, Valid: hasInvitation}, Body: body})
	staffResult(w, raw, err)
}
func (a Identity) IssueStaffInvitation(w http.ResponseWriter, r *http.Request, id int64) {
	a.staffRequest(w, r, "issue", id, openapi_types.UUID{}, false)
}
func (a Identity) RevokeStaffInvitation(w http.ResponseWriter, r *http.Request, id int64, invitationId openapi_types.UUID) {
	a.staffRequest(w, r, "revoke", id, invitationId, true)
}
func (a Identity) DecideStaffInvitation(w http.ResponseWriter, r *http.Request, invitationId openapi_types.UUID) {
	a.staffRequest(w, r, "decide", 0, invitationId, true)
}
func (a Identity) PublishOperatorStaffPolicy(w http.ResponseWriter, r *http.Request) {
	a.staffRequest(w, r, "publish", 0, openapi_types.UUID{}, false)
}

func (a Identity) CreateMyStaffInvitationCode(w http.ResponseWriter, r *http.Request) {
	a.staffRead(w, r, "code", 0)
}
