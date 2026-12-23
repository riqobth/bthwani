package content

import (
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Content) ListPublicBannerPage(w http.ResponseWriter, r *http.Request, p httpapi.ListPublicBannerPageParams) {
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
	raw, err := a.queries.PublicBannerPage(r.Context(), before)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var rows []httpapi.MerchandisingBanner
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
	httpapi.WriteJSON(w, 200, httpapi.PublicBannerPage{Items: rows, NextBefore: next})
}
