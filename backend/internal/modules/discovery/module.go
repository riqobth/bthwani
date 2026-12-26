package discovery

import (
	"encoding/json"
	"net/http"
	"strconv"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type Discovery struct {
	queries  *queries.Queries
	subject  func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	operator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New(db *pgxpool.Pool, subject, operator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Discovery {
	return &Discovery{queries: queries.New(db), subject: subject, operator: operator}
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
			(v.Score == nil || (*v.Score >= 1 && *v.Score <= 5)) && (!desired.Valid || (v.Score != nil && *v.Score == int(desired.Int32)))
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
	score, valid := httpapi.ParseStrictInt32(fields["score"], 1, 5)
	if !ok || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	d.orderRating(w, r, id, pgtype.Int4{Int32: score, Valid: true})
}
func validPublishedStoreRating(v httpapi.StoreRatingSummary, id int64) bool {
	const maxSafe = int64(9007199254740991)
	if v.StoreId != id || v.Count < 0 || v.Count > maxSafe || v.Total < 0 || v.Total > maxSafe || len(v.Counts) != 5 {
		return false
	}
	var count, total int64
	for i, n := range v.Counts {
		if n < 0 || n > maxSafe {
			return false
		}
		count += n
		total += int64(i+1) * n
	}
	return count == v.Count && total == v.Total
}
func (d Discovery) GetPublishedStoreRating(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.StoreRating(r.Context(), id)
	respond(w, raw, err, func(raw []byte) bool {
		var v httpapi.StoreRatingSummary
		var fields map[string]json.RawMessage
		if json.Unmarshal(raw, &fields) != nil || len(fields) != 4 {
			return false
		}
		for _, key := range []string{"storeId", "count", "total"} {
			var n *int64
			if json.Unmarshal(fields[key], &n) != nil || n == nil {
				return false
			}
		}
		var buckets []*int64
		if json.Unmarshal(fields["counts"], &buckets) != nil || len(buckets) != 5 {
			return false
		}
		for _, bucket := range buckets {
			if bucket == nil {
				return false
			}
		}
		return json.Unmarshal(raw, &v) == nil && validPublishedStoreRating(v, id)
	})
}

func reviewScore(score int) bool { return score >= 1 && score <= 5 }
func validOperatorReview(v httpapi.OperatorStoreReview) bool {
	return httpapi.ValidSafeID(v.Id) && httpapi.ValidSafeID(v.OrderId) && httpapi.ValidSafeID(v.StoreId) &&
		reviewScore(v.Score) && v.State.Valid() && !v.CreatedAt.IsZero() && httpapi.ValidTextField(v.Body, 500)
}
func customerReviewResult(raw []byte, id int64) bool {
	var v httpapi.CustomerStoreReview
	if json.Unmarshal(raw, &v) != nil || v.OrderId != id || !v.State.Valid() {
		return false
	}
	if string(v.State) == "none" {
		return v.Body == nil
	}
	return v.Body != nil && httpapi.ValidTextField(*v.Body, 500)
}
func (d Discovery) GetCustomerStoreReview(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := d.subject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.CustomerReview(r.Context(), queries.CustomerReviewParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id})
	respond(w, raw, err, func(raw []byte) bool { return customerReviewResult(raw, id) })
}
func (d Discovery) SubmitCustomerStoreReview(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := d.subject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStringFields(r.Body, 4096, "body")
	if !ok || !httpapi.ValidTextField(f["body"], 500) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.CustomerReview(r.Context(), queries.CustomerReviewParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Submitted: pgtype.Text{String: f["body"], Valid: true}})
	respond(w, raw, err, func(raw []byte) bool {
		var v httpapi.CustomerStoreReview
		return customerReviewResult(raw, id) && json.Unmarshal(raw, &v) == nil && v.Body != nil && *v.Body == f["body"]
	})
}
func reviewCursor(r *http.Request, before *int64) (pgtype.Int8, bool) {
	if len(r.URL.Query()["before"]) > 1 || (before != nil && !httpapi.ValidSafeID(*before)) {
		return pgtype.Int8{}, false
	}
	if before == nil {
		return pgtype.Int8{}, true
	}
	return pgtype.Int8{Int64: *before, Valid: true}, true
}
func (d Discovery) ListOperatorStoreReviews(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorStoreReviewsParams) {
	subject, ok := d.operator(w, r)
	if !ok {
		return
	}
	cut, ok := reviewCursor(r, p.Before)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.ReviewQueue(r.Context(), queries.ReviewQueueParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeID: cut})
	respond(w, raw, err, func(raw []byte) bool {
		var page httpapi.OperatorStoreReviewPage
		if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 20 || (page.More && len(page.Items) != 20) {
			return false
		}
		for i, v := range page.Items {
			if !validOperatorReview(v) || string(v.State) != "pending" || (p.Before != nil && v.Id >= *p.Before) || (i > 0 && page.Items[i-1].Id <= v.Id) {
				return false
			}
		}
		return true
	})
}
func (d Discovery) DecideOperatorStoreReview(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := d.operator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStringFields(r.Body, 4096, "decision", "note")
	if !ok || (f["decision"] != "published" && f["decision"] != "rejected") || !httpapi.ValidTextField(f["note"], 500) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.DecideReview(r.Context(), queries.DecideReviewParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Decision: f["decision"], Note: f["note"]})
	respond(w, raw, err, func(raw []byte) bool {
		var v httpapi.OperatorStoreReview
		return json.Unmarshal(raw, &v) == nil && validOperatorReview(v) && v.Id == id && string(v.State) == f["decision"]
	})
}
func (d Discovery) ListPublishedStoreReviews(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListPublishedStoreReviewsParams) {
	cut, ok := reviewCursor(r, p.Before)
	if !ok || !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.PublicReviews(r.Context(), queries.PublicReviewsParams{Target: id, BeforeID: cut})
	respond(w, raw, err, func(raw []byte) bool {
		var page httpapi.PublicStoreReviewPage
		if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 20 || (page.More && len(page.Items) != 20) {
			return false
		}
		for i, v := range page.Items {
			if !httpapi.ValidSafeID(v.Id) || !reviewScore(v.Score) || !httpapi.ValidTextField(v.Body, 500) || v.PublishedAt.IsZero() || (p.Before != nil && v.Id >= *p.Before) || (i > 0 && page.Items[i-1].Id <= v.Id) {
				return false
			}
		}
		return true
	})
}
