package discovery

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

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
