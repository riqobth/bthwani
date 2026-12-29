package discovery

import (
	"encoding/json"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"net/http"
	"time"
)

func (d Discovery) ListPublishedOperatorStoreReviews(w http.ResponseWriter, r *http.Request, p httpapi.ListPublishedOperatorStoreReviewsParams) {
	s, ok := d.operator(w, r)
	if !ok {
		return
	}
	cut, ok := reviewCursor(r, p.Before)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	var raw []byte
	var err error
	raw, err = d.queries.PublishedReviewQueue(r.Context(), queries.PublishedReviewQueueParams{Subject: pgtype.UUID{Bytes: s, Valid: true}, BeforeID: cut})
	respond(w, raw, err, func(raw []byte) bool {
		var page httpapi.OperatorStoreReviewPage
		if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 20 || (page.More && len(page.Items) != 20) {
			return false
		}
		for i, v := range page.Items {
			if !validOperatorReview(v) || string(v.State) != "published" || (p.Before != nil && v.Id >= *p.Before) || (i > 0 && page.Items[i-1].Id <= v.Id) {
				return false
			}
		}
		return true
	})
}

func (d Discovery) lifecycle(w http.ResponseWriter, r *http.Request, id, store int64, action string) {
	var subject [16]byte
	if action == "remove" {
		s, ok := d.operator(w, r)
		if !ok {
			return
		}
		subject = s
	} else {
		s, ok := d.subject(w, r)
		if !ok {
			return
		}
		subject = s
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields := []string{"revision"}
	if action == "remove" {
		fields = append(fields, "note")
	} else if action != "withdraw" {
		fields = append(fields, "body")
	}
	f, ok := httpapi.DecodeStringFields(r.Body, 4096, fields...)
	rev, valid := reviewRevision(f["revision"])
	body := f["body"]
	if action == "remove" {
		body = f["note"]
	}
	if !ok || !valid || (action != "withdraw" && !httpapi.ValidTextField(body, 500)) {
		httpapi.WriteError(w, 400)
		return
	}
	var raw []byte
	var err error
	raw, err = d.queries.ReviewLifecycle(r.Context(), queries.ReviewLifecycleParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Store: store, Expected: rev, Action: action, Body: body})
	respond(w, raw, err, func(raw []byte) bool { var v map[string]any; return json.Unmarshal(raw, &v) == nil && v != nil })
}
func (d Discovery) WithdrawCustomerStoreReview(w http.ResponseWriter, r *http.Request, id int64) {
	d.lifecycle(w, r, id, 0, "withdraw")
}
func (d Discovery) RemoveOperatorStoreReview(w http.ResponseWriter, r *http.Request, id int64) {
	d.lifecycle(w, r, id, 0, "remove")
}
func (d Discovery) ReplyMerchantStoreReview(w http.ResponseWriter, r *http.Request, id, reviewId int64) {
	d.lifecycle(w, r, reviewId, id, "reply")
}
func (d Discovery) ReportMerchantStoreReview(w http.ResponseWriter, r *http.Request, id, reviewId int64) {
	d.lifecycle(w, r, reviewId, id, "report")
}
func (d Discovery) ListMerchantStoreReviews(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListMerchantStoreReviewsParams) {
	s, ok := d.subject(w, r)
	if !ok {
		return
	}
	cut, ok := reviewCursor(r, p.Before)
	if !ok || !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var raw []byte
	var err error
	raw, err = d.queries.MerchantReviews(r.Context(), queries.MerchantReviewsParams{Subject: pgtype.UUID{Bytes: s, Valid: true}, Store: id, BeforeID: cut})
	respond(w, raw, err, func(raw []byte) bool {
		var v httpapi.MerchantStoreReviewPage
		return json.Unmarshal(raw, &v) == nil && v.Items != nil && len(v.Items) <= 20
	})
}

func validReviewReport(v httpapi.OperatorStoreReviewReport) bool {
	return httpapi.ValidSafeID(v.Id) && httpapi.ValidSafeID(v.ReviewId) && httpapi.ValidSafeID(v.StoreId) &&
		reviewScore(v.Score) && httpapi.ValidTextField(v.Body, 500) && httpapi.ValidTextField(v.Report, 500) &&
		!v.CreatedAt.IsZero() && ((v.Resolution == nil && v.ResolvedAt == nil) ||
		(v.Resolution != nil && httpapi.ValidTextField(*v.Resolution, 500) && v.ResolvedAt != nil && !v.ResolvedAt.IsZero()))
}
func (d Discovery) ListOperatorStoreReviewReports(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorStoreReviewReportsParams) {
	s, ok := d.operator(w, r)
	if !ok {
		return
	}
	cut, ok := reviewCursor(r, p.Before)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.ReviewReportQueue(r.Context(), queries.ReviewReportQueueParams{Subject: pgtype.UUID{Bytes: s, Valid: true}, BeforeID: cut})
	respond(w, raw, err, func(raw []byte) bool {
		var page httpapi.OperatorStoreReviewReportPage
		if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 20 || (page.More && len(page.Items) != 20) {
			return false
		}
		for i, v := range page.Items {
			if !validReviewReport(v) || (p.Before != nil && v.Id >= *p.Before) || (i > 0 && page.Items[i-1].Id <= v.Id) {
				return false
			}
		}
		return true
	})
}
func (d Discovery) ResolveOperatorStoreReviewReport(w http.ResponseWriter, r *http.Request, id int64) {
	s, ok := d.operator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStringFields(r.Body, 4096, "note")
	if !ok || !httpapi.ValidTextField(f["note"], 500) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.ResolveReviewReport(r.Context(), queries.ResolveReviewReportParams{Subject: pgtype.UUID{Bytes: s, Valid: true}, Target: id, Note: f["note"]})
	respond(w, raw, err, func(raw []byte) bool {
		var v httpapi.StoreReviewReportResolution
		return json.Unmarshal(raw, &v) == nil && v.Id == id && v.Resolution == f["note"] && !v.ResolvedAt.Equal(time.Time{})
	})
}
