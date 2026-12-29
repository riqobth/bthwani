package merchants

import (
	"encoding/json"
	"fmt"
	"math"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Merchants) GetStoreBusinessLinks(w http.ResponseWriter, r *http.Request, id int64, params httpapi.GetStoreBusinessLinksParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.branchSubject(w, r, id)
	if !ok {
		return
	}
	after := int64(0)
	if params.After != nil {
		after = *params.After
	}
	if after < 0 || after > 9007199254740991 || len(r.URL.Query()["after"]) > 1 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreBusinessLinks(r.Context(), queries.StoreBusinessLinksParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, AfterID: after})
	if err == nil && string(raw) == "403" {
		httpapi.WriteError(w, 403)
		return
	}
	var result httpapi.StoreBusinessLinks
	if err != nil || json.Unmarshal(raw, &result) != nil || result.Members == nil || result.Candidates == nil || len(result.Members) > 19 || len(result.Candidates) > 30 {
		httpapi.WriteError(w, 503)
		return
	}
	if _, ok := httpapi.ParseStrictInt64(json.Number(result.Revision), 0, math.MaxInt64); !ok {
		httpapi.WriteError(w, 503)
		return
	}
	for _, list := range [][]httpapi.StoreBusinessMember{result.Members, result.Candidates} {
		for _, member := range list {
			if !httpapi.ValidSafeID(member.Id) || member.Id == id || !httpapi.ValidTextField(member.Name, 100) {
				httpapi.WriteError(w, 503)
				return
			}
		}
	}
	if result.Next != nil && (!httpapi.ValidSafeID(*result.Next) || *result.Next <= after) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}

func (a Merchants) ChangeStoreBusinessLink(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.branchSubject(w, r, id)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 2048, []string{"requestId", "action", "expectedRevision"}, []string{"otherStoreId"})
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	keyText, _ := fields["requestId"].(string)
	key, keyOK := httpapi.ParseNonNilUUID(keyText)
	action, _ := fields["action"].(string)
	revision, _ := fields["expectedRevision"].(string)
	expected, revOK := httpapi.ParseStrictInt64(json.Number(revision), 0, math.MaxInt64)
	var other pgtype.Int8
	if value, exists := fields["otherStoreId"]; exists {
		n, valid := httpapi.ParseStrictInt64(value, 1, 9007199254740991)
		if !valid || n == id {
			httpapi.WriteError(w, 400)
			return
		}
		other = pgtype.Int8{Int64: n, Valid: true}
	}
	if !keyOK || !revOK || (action != "link" && action != "unlink") || (action == "link") != other.Valid {
		httpapi.WriteError(w, 400)
		return
	}
	result, err := a.queries.ChangeStoreBusinessLink(r.Context(), queries.ChangeStoreBusinessLinkParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Other: other, Action: action, Expected: expected, RequestKey: pgtype.UUID{Bytes: key, Valid: true},
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch result {
	case -4:
		httpapi.WriteError(w, 403)
	case -2:
		httpapi.WriteError(w, 400)
	case -1:
		httpapi.WriteError(w, 409)
	default:
		if result < 0 {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, httpapi.StoreBusinessLinkReceipt{Revision: fmt.Sprint(result)})
	}
}

func (a Merchants) GetRelatedPublicStores(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.RelatedPublicStores(r.Context(), id)
	var rows []httpapi.RelatedPublicStore
	if err != nil || json.Unmarshal(raw, &rows) != nil || rows == nil || len(rows) > 20 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, row := range rows {
		if !httpapi.ValidSafeID(row.Id) || row.ServiceAreaIds == nil || row.Location != nil &&
			(math.IsNaN(row.Location.Latitude) || math.IsNaN(row.Location.Longitude) || row.Location.Latitude < -90 || row.Location.Latitude > 90 ||
				row.Location.Longitude < -180 || row.Location.Longitude > 180) {
			httpapi.WriteError(w, 503)
			return
		}
		for _, area := range row.ServiceAreaIds {
			if !httpapi.ValidSafeID(area) {
				httpapi.WriteError(w, 503)
				return
			}
		}
	}
	httpapi.WriteJSON(w, 200, rows)
}
