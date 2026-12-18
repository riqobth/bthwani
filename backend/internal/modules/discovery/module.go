package discovery

import (
	"encoding/json"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type Discovery struct {
	queries *queries.Queries
	subject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New(db *pgxpool.Pool, subject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Discovery {
	return &Discovery{queries: queries.New(db), subject: subject}
}
func respond(w http.ResponseWriter, raw []byte, err error, valid func([]byte) bool) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	if !valid(raw) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}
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
func (d Discovery) ListFavoriteStores(w http.ResponseWriter, r *http.Request, p httpapi.ListFavoriteStoresParams) {
	subject, ok := d.subject(w, r)
	if !ok {
		return
	}
	if len(r.URL.Query()["before"]) > 1 || (p.Before != nil && !httpapi.ValidSafeID(*p.Before)) {
		httpapi.WriteError(w, 400)
		return
	}
	var cut pgtype.Int8
	if p.Before != nil {
		cut = pgtype.Int8{Int64: *p.Before, Valid: true}
	}
	raw, err := d.queries.ListFavorites(r.Context(), queries.ListFavoritesParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeID: cut})
	respond(w, raw, err, func(raw []byte) bool {
		var page httpapi.FavoriteStorePage
		if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 50 || (page.More && len(page.Items) != 50) {
			return false
		}
		for i, item := range page.Items {
			id := item.StoreId
			if !httpapi.ValidTextField(item.Name, 100) {
				return false
			}
			if !httpapi.ValidSafeID(id) || (p.Before != nil && id >= *p.Before) || (i > 0 && page.Items[i-1].StoreId <= id) {
				return false
			}
		}
		return true
	})
}
