package discovery

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (d Discovery) orderRating(w http.ResponseWriter, r *http.Request, id int64, desired pgtype.Int4, expected pgtype.Int8) {
	subject, ok := d.subject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.OrderStoreRating(r.Context(), queries.OrderStoreRatingParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Desired: desired, Expected: expected})
	respond(w, raw, err, func(raw []byte) bool {
		var v httpapi.OrderStoreRating
		return json.Unmarshal(raw, &v) == nil && v.OrderId == id && httpapi.ValidSafeID(v.StoreId) &&
			((v.Score == nil && v.Revision == nil) || (v.Score != nil && *v.Score >= 1 && *v.Score <= 5 && v.Revision != nil && validReviewRevision(*v.Revision))) && (!desired.Valid || (v.Score != nil && *v.Score == int(desired.Int32)))
	})
}

func (d Discovery) GetOrderStoreRating(w http.ResponseWriter, r *http.Request, id int64) {
	d.orderRating(w, r, id, pgtype.Int4{}, pgtype.Int8{})
}

func (d Discovery) SetOrderStoreRating(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 1024, []string{"score"}, []string{"revision"})
	score, valid := httpapi.ParseStrictInt32(fields["score"], 1, 5)
	if !ok || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	var expected pgtype.Int8
	if raw, exists := fields["revision"]; exists {
		rev, ok := raw.(string)
		n, valid := reviewRevision(rev)
		if !ok || !valid {
			httpapi.WriteError(w, 400)
			return
		}
		expected = pgtype.Int8{Int64: n, Valid: true}
	}
	d.orderRating(w, r, id, pgtype.Int4{Int32: score, Valid: true}, expected)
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
