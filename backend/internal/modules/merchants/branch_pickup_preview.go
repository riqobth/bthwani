package merchants

import (
	"encoding/json"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Merchants) PreviewBranchPickup(w http.ResponseWriter, r *http.Request, store int64) {
	subject, ok := a.branchSubject(w, r, store)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 4096, []string{"branchId", "serviceAreaId", "enabled", "pickupPublic"}, nil)
	branchText, branchOK := fields["branchId"].(string)
	branch, err := uuid.Parse(branchText)
	area, areaOK := httpapi.ParseStrictInt64(fields["serviceAreaId"], 1, 9007199254740991)
	enabled, enabledOK := fields["enabled"].(bool)
	public, publicOK := fields["pickupPublic"].(bool)
	if !ok || !branchOK || err != nil || branch == uuid.Nil || branch.String() != branchText || !areaOK || !enabledOK || !publicOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PreviewBranchPickup(r.Context(), queries.PreviewBranchPickupParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: store, Branch: pgtype.UUID{Bytes: branch, Valid: true},
		Area: area, Enabled: enabled, PublicAddress: public,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "404":
		httpapi.WriteError(w, 404)
	case "400":
		httpapi.WriteError(w, 400)
	default:
		var result struct {
			StorePublished *bool  `json:"storePublished"`
			PickupEnabled  *bool  `json:"pickupEnabled"`
			AreaActive     *bool  `json:"areaActive"`
			SavedListed    *bool  `json:"savedListed"`
			ProposedListed *bool  `json:"proposedListed"`
			Revision       string `json:"revision"`
		}
		if json.Unmarshal(raw, &result) != nil || result.StorePublished == nil || result.PickupEnabled == nil ||
			result.AreaActive == nil || result.SavedListed == nil || result.ProposedListed == nil || result.Revision == "" {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, result)
	}
}
