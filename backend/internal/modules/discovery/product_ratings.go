package discovery

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (d Discovery) orderProductRatings(w http.ResponseWriter, r *http.Request, id int64, product pgtype.Int8, score pgtype.Int4, revision pgtype.Int8) {
	subject, ok := d.subject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.OrderProductRatings(r.Context(), queries.OrderProductRatingsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Product: product, Desired: score, Expected: revision,
	})
	respond(w, raw, err, func(raw []byte) bool {
		var v httpapi.OrderProductRatings
		if json.Unmarshal(raw, &v) != nil || v.OrderId != id || v.Items == nil || len(v.Items) > 50 {
			return false
		}
		found := !product.Valid
		for i, item := range v.Items {
			if !httpapi.ValidSafeID(item.ProductId) || !httpapi.ValidTextField(item.Title, 120) ||
				(i > 0 && v.Items[i-1].ProductId >= item.ProductId) ||
				(item.Score == nil) != (item.Revision == nil) ||
				(item.Score != nil && (*item.Score < 1 || *item.Score > 5 || !validReviewRevision(*item.Revision))) {
				return false
			}
			if product.Valid && item.ProductId == product.Int64 {
				found = item.Score != nil && *item.Score == int(score.Int32)
			}
		}
		return found
	})
}

func (d Discovery) GetOrderProductRatings(w http.ResponseWriter, r *http.Request, id int64) {
	d.orderProductRatings(w, r, id, pgtype.Int8{}, pgtype.Int4{}, pgtype.Int8{})
}

func (d Discovery) SetOrderProductRating(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 1024, []string{"productId", "score"}, []string{"revision"})
	product, pok := httpapi.ParseStrictInt64(f["productId"], 1, 9007199254740991)
	score, sok := httpapi.ParseStrictInt32(f["score"], 1, 5)
	if !ok || !pok || !sok {
		httpapi.WriteError(w, 400)
		return
	}
	var revision pgtype.Int8
	if value, exists := f["revision"]; exists {
		s, ok := value.(string)
		n, valid := reviewRevision(s)
		if !ok || !valid {
			httpapi.WriteError(w, 400)
			return
		}
		revision = pgtype.Int8{Int64: n, Valid: true}
	}
	d.orderProductRatings(w, r, id, pgtype.Int8{Int64: product, Valid: true}, pgtype.Int4{Int32: score, Valid: true}, revision)
}

func (d Discovery) GetOfferProductRating(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.OfferProductRating(r.Context(), id)
	respond(w, raw, err, func(raw []byte) bool {
		var fields map[string]*int64
		var v httpapi.OfferProductRating
		if json.Unmarshal(raw, &fields) != nil || len(fields) != 4 || fields["count"] == nil || fields["total"] == nil {
			return false
		}
		return json.Unmarshal(raw, &v) == nil && v.OfferId == id && httpapi.ValidSafeID(v.ProductId) &&
			v.Count >= 0 && v.Total >= v.Count && v.Total <= 9007199254740991 && v.Count <= v.Total && v.Count >= (v.Total+4)/5
	})
}
