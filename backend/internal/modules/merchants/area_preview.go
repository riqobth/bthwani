package merchants

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Merchants) PreviewStoreArea(w http.ResponseWriter, r *http.Request, store int64) {
	subject, ok := a.branchSubject(w, r, store)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 8192, []string{"serviceAreaId", "serviceAreaIds"}, nil)
	area, areaOK := httpapi.ParseStrictInt64(fields["serviceAreaId"], 1, 9007199254740991)
	proposed, proposedOK := decodeServiceAreaIDs(fields["serviceAreaIds"])
	if !ok || !areaOK || !proposedOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PreviewStoreArea(r.Context(), queries.PreviewStoreAreaParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: store, Area: area, Proposed: proposed,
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
			AreaActive      *bool  `json:"areaActive"`
			SavedCovered    *bool  `json:"savedCovered"`
			ProposedCovered *bool  `json:"proposedCovered"`
			ProposalValid   *bool  `json:"proposalValid"`
			Revision        string `json:"revision"`
		}
		if json.Unmarshal(raw, &result) != nil || result.AreaActive == nil || result.SavedCovered == nil ||
			result.ProposedCovered == nil || result.ProposalValid == nil || result.Revision == "" {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, result)
	}
}
