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
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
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

func (d Discovery) orderRating(w http.ResponseWriter, r *http.Request, id int64, desired pgtype.Int4) {
	subject, ok := d.subject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.OrderStoreRating(r.Context(), queries.OrderStoreRatingParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Desired: desired})
	respond(w, raw, err, func(raw []byte) bool {
		var v httpapi.OrderStoreRating
		return json.Unmarshal(raw, &v) == nil && v.OrderId == id && httpapi.ValidSafeID(v.StoreId) &&
			(v.Score == nil || (*v.Score >= 1 && *v.Score <= 5)) && (!desired.Valid || (v.Score != nil && int32(*v.Score) == desired.Int32))
	})
}
func (d Discovery) GetOrderStoreRating(w http.ResponseWriter, r *http.Request, id int64) {
	d.orderRating(w, r, id, pgtype.Int4{})
}
func (d Discovery) SetOrderStoreRating(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 1024, "score")
	score, valid := httpapi.ParseStrictInt64(fields["score"], 1, 5)
	if !ok || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	d.orderRating(w, r, id, pgtype.Int4{Int32: int32(score), Valid: true})
}
func (d Discovery) GetPublishedStoreRating(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.StoreRating(r.Context(), id)
	respond(w, raw, err, func(raw []byte) bool {
		var v httpapi.StoreRatingSummary
		return json.Unmarshal(raw, &v) == nil && v.StoreId == id && v.Count >= 0 && v.Count <= 9007199254740991 &&
			v.Total >= v.Count && v.Total <= 9007199254740991 && (v.Count > 1801439850948198 || v.Total <= 5*v.Count)
	})
}
