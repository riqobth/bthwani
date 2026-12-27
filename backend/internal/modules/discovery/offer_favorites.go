package discovery

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (d Discovery) offerFavorite(w http.ResponseWriter, r *http.Request, id int64, desired pgtype.Bool) {
	subject, ok := d.subject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.OfferFavoriteState(r.Context(), queries.OfferFavoriteStateParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Desired: desired,
	})
	respond(w, raw, err, func(raw []byte) bool {
		var f httpapi.FavoriteOffer
		return json.Unmarshal(raw, &f) == nil && f.ItemId == id && (!desired.Valid || f.Saved == desired.Bool)
	})
}
func (d Discovery) GetFavoriteOffer(w http.ResponseWriter, r *http.Request, id int64) {
	d.offerFavorite(w, r, id, pgtype.Bool{})
}
func (d Discovery) SaveFavoriteOffer(w http.ResponseWriter, r *http.Request, id int64) {
	d.offerFavorite(w, r, id, pgtype.Bool{Bool: true, Valid: true})
}
func (d Discovery) RemoveFavoriteOffer(w http.ResponseWriter, r *http.Request, id int64) {
	d.offerFavorite(w, r, id, pgtype.Bool{Bool: false, Valid: true})
}
func (d Discovery) ListFavoriteOffers(w http.ResponseWriter, r *http.Request, p httpapi.ListFavoriteOffersParams) {
	subject, ok := d.subject(w, r)
	if !ok {
		return
	}
	values := r.URL.Query()
	if len(values["before"]) > 1 || len(values["storeId"]) > 1 || len(values["offerIds"]) > 1 ||
		(p.Before != nil && !httpapi.ValidSafeID(*p.Before)) || (p.StoreId != nil && !httpapi.ValidSafeID(*p.StoreId)) ||
		(p.OfferIds != nil && (p.Before != nil || p.StoreId != nil)) {
		httpapi.WriteError(w, 400)
		return
	}
	var before, store pgtype.Int8
	if p.Before != nil {
		before = pgtype.Int8{Int64: *p.Before, Valid: true}
	}
	if p.StoreId != nil {
		store = pgtype.Int8{Int64: *p.StoreId, Valid: true}
	}
	var ids []int64
	var selected map[int64]bool
	if p.OfferIds != nil {
		var valid bool
		ids, selected, valid = favoriteSelection(*p.OfferIds)
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
	}
	raw, err := d.queries.SelectOfferFavorites(r.Context(), queries.SelectOfferFavoritesParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeID: before, OfferIds: ids, StoreID: store,
	})
	respond(w, raw, err, func(raw []byte) bool {
		var page httpapi.FavoriteOfferPage
		if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 50 || (page.More && (selected != nil || len(page.Items) != 50)) {
			return false
		}
		for i, item := range page.Items {
			if !httpapi.ValidSafeID(item.ItemId) || !httpapi.ValidSafeID(item.StoreId) || !httpapi.ValidTextField(item.Title, 120) ||
				(selected != nil && !selected[item.ItemId]) || (p.Before != nil && item.ItemId >= *p.Before) ||
				(p.StoreId != nil && item.StoreId != *p.StoreId) || (i > 0 && page.Items[i-1].ItemId <= item.ItemId) {
				return false
			}
		}
		return true
	})
}
func (d Discovery) GetPopularStoreOffers(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.PopularOffers(r.Context(), id)
	respond(w, raw, err, func(raw []byte) bool {
		var ids httpapi.PopularOfferIds
		if json.Unmarshal(raw, &ids) != nil || ids == nil || len(ids) > 50 {
			return false
		}
		seen := make(map[int64]bool, len(ids))
		for _, id := range ids {
			if !httpapi.ValidSafeID(id) || seen[id] {
				return false
			}
			seen[id] = true
		}
		return true
	})
}
