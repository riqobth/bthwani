package promotions

import (
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/riqobth/bthwani/backend/internal/modules/promotions/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Promotions) ListPublicCampaignPage(w http.ResponseWriter, r *http.Request, p httpapi.ListPublicCampaignPageParams) {
	before := int64(0)
	query := r.URL.Query()
	if len(query) > 1 || (len(query) == 1 && len(query["before"]) != 1) {
		httpapi.WriteError(w, 400)
		return
	}
	if p.Before != nil {
		before = *p.Before
		if !httpapi.ValidSafeID(before) || strconv.FormatInt(before, 10) != query.Get("before") {
			httpapi.WriteError(w, 400)
			return
		}
	}
	raw, err := a.queries.PublicCampaignPage(r.Context(), before)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var rows []httpapi.PublicCampaignDetail
	if json.Unmarshal(raw, &rows) != nil || rows == nil || len(rows) > 25 {
		httpapi.WriteError(w, 503)
		return
	}
	var next *int64
	if len(rows) > 24 {
		cursor := rows[23].Id
		next = &cursor
		rows = rows[:24]
	}
	httpapi.WriteJSON(w, 200, httpapi.PublicCampaignPage{Items: rows, NextBefore: next})
}

func (a Promotions) GetPublicCampaignDetail(w http.ResponseWriter, r *http.Request, id, campaignID int64, p httpapi.GetPublicCampaignDetailParams) {
	query := r.URL.Query()
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(campaignID) || len(query) != 1 ||
		len(query["marketplace"]) != 1 || (query.Get("marketplace") != "true" && query.Get("marketplace") != "false") {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublicCampaignDetail(r.Context(), queries.PublicCampaignDetailParams{
		StoreID: id, CampaignID: campaignID, Market: p.Marketplace,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var detail httpapi.PublicCampaignDetail
	if json.Unmarshal(raw, &detail) != nil || detail.Id != campaignID || detail.StoreId != id {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, detail)
}
