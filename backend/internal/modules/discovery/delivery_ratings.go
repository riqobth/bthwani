package discovery

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validDeliveryScore(score *int) bool { return score == nil || *score >= 1 && *score <= 5 }

func (d Discovery) orderDeliveryRating(w http.ResponseWriter, r *http.Request, id int64, score pgtype.Int4, revision pgtype.Int8) {
	subject, ok := d.subject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.OrderDeliveryRating(r.Context(), queries.OrderDeliveryRatingParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Desired: score, Expected: revision,
	})
	respond(w, raw, err, func(raw []byte) bool {
		var v httpapi.OrderDeliveryRating
		var fields map[string]json.RawMessage
		if json.Unmarshal(raw, &fields) != nil || len(fields) != 4 || fields["score"] == nil || fields["revision"] == nil || fields["eligible"] == nil {
			return false
		}
		return json.Unmarshal(raw, &v) == nil && v.OrderId == id && validDeliveryScore(v.Score) &&
			(v.Score == nil) == (v.Revision == nil) && (v.Revision == nil || validReviewRevision(*v.Revision)) &&
			(v.Eligible || v.Score == nil) && (!score.Valid || v.Eligible && v.Score != nil && *v.Score == int(score.Int32))
	})
}

func (d Discovery) GetOrderDeliveryRating(w http.ResponseWriter, r *http.Request, id int64) {
	d.orderDeliveryRating(w, r, id, pgtype.Int4{}, pgtype.Int8{})
}
func (d Discovery) SetOrderDeliveryRating(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 1024, []string{"score"}, []string{"revision"})
	score, valid := httpapi.ParseStrictInt32(f["score"], 1, 5)
	if !ok || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	var revision pgtype.Int8
	if raw, exists := f["revision"]; exists {
		s, ok := raw.(string)
		n, valid := reviewRevision(s)
		if !ok || !valid {
			httpapi.WriteError(w, 400)
			return
		}
		revision = pgtype.Int8{Int64: n, Valid: true}
	}
	d.orderDeliveryRating(w, r, id, pgtype.Int4{Int32: score, Valid: true}, revision)
}
func (d Discovery) GetCaptainDeliveryRating(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := d.subject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.CaptainDeliveryRating(r.Context(), queries.CaptainDeliveryRatingParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id,
	})
	respond(w, raw, err, func(raw []byte) bool {
		var v httpapi.CaptainDeliveryRating
		var fields map[string]json.RawMessage
		return json.Unmarshal(raw, &fields) == nil && len(fields) == 2 && fields["score"] != nil &&
			json.Unmarshal(raw, &v) == nil && v.OrderId == id && validDeliveryScore(v.Score)
	})
}
