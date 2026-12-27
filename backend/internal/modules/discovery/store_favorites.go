package discovery

import (
	"encoding/json"
	"net/http"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (d Discovery) state(w http.ResponseWriter, r *http.Request, id int64, desired pgtype.Bool) {
	subject, ok := d.subject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.FavoriteState(r.Context(), queries.FavoriteStateParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Desired: desired})
	respond(w, raw, err, func(raw []byte) bool {
		var f httpapi.FavoriteStore
		return json.Unmarshal(raw, &f) == nil && f.StoreId == id && (!desired.Valid || f.Saved == desired.Bool)
	})
}

func (d Discovery) GetFavoriteStore(w http.ResponseWriter, r *http.Request, id int64) {
	d.state(w, r, id, pgtype.Bool{})
}

func (d Discovery) SaveFavoriteStore(w http.ResponseWriter, r *http.Request, id int64) {
	d.state(w, r, id, pgtype.Bool{Bool: true, Valid: true})
}

func (d Discovery) RemoveFavoriteStore(w http.ResponseWriter, r *http.Request, id int64) {
	d.state(w, r, id, pgtype.Bool{Bool: false, Valid: true})
}

func favoriteSelection(value string) ([]int64, map[int64]bool, bool) {
	if len(value) == 0 || len(value) > 849 {
		return nil, nil, false
	}
	parts := strings.Split(value, ",")
	if len(parts) > 50 {
		return nil, nil, false
	}
	ids := make([]int64, 0, len(parts))
	seen := make(map[int64]bool, len(parts))
	for _, part := range parts {
		id, err := strconv.ParseInt(part, 10, 64)
		if err != nil || !httpapi.ValidSafeID(id) || strconv.FormatInt(id, 10) != part || seen[id] {
			return nil, nil, false
		}
		ids = append(ids, id)
		seen[id] = true
	}
	return ids, seen, true
}

func (d Discovery) ListFavoriteStores(w http.ResponseWriter, r *http.Request, p httpapi.ListFavoriteStoresParams) {
	subject, ok := d.subject(w, r)
	if !ok {
		return
	}
	values := r.URL.Query()
	storeValues, selecting := values["storeIds"]
	if len(values["before"]) > 1 || (p.Before != nil && !httpapi.ValidSafeID(*p.Before)) ||
		(selecting && (len(storeValues) != 1 || len(values["before"]) > 0)) {
		httpapi.WriteError(w, 400)
		return
	}
	var cut pgtype.Int8
	if p.Before != nil {
		cut = pgtype.Int8{Int64: *p.Before, Valid: true}
	}
	var ids []int64
	var selected map[int64]bool
	if selecting {
		var valid bool
		ids, selected, valid = favoriteSelection(storeValues[0])
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
	}
	raw, err := d.queries.SelectFavorites(r.Context(), queries.SelectFavoritesParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeID: cut, StoreIds: ids,
	})
	respond(w, raw, err, func(raw []byte) bool {
		var page httpapi.FavoriteStorePage
		if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 50 || (page.More && (selected != nil || len(page.Items) != 50)) {
			return false
		}
		for i, item := range page.Items {
			id := item.StoreId
			if !httpapi.ValidTextField(item.Name, 100) {
				return false
			}
			if !httpapi.ValidSafeID(id) || (selected != nil && !selected[id]) || (p.Before != nil && id >= *p.Before) || (i > 0 && page.Items[i-1].StoreId <= id) {
				return false
			}
		}
		return true
	})
}
