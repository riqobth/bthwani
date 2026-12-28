package catalog

import (
	"bytes"
	"encoding/json"
	"net/http"
	"regexp"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var reportVersion = regexp.MustCompile("^[a-f0-9]{64}$")

func validProductReview(r httpapi.ProductReportReview) bool {
	return httpapi.ValidSafeID(r.CaseId) && httpapi.ValidSafeID(r.ActorId) && reportVersion.MatchString(r.Version) &&
		r.Decision.Valid() && httpapi.ValidTextField(r.Reason, 1000) && !r.CreatedAt.IsZero() &&
		(r.Current == nil || httpapi.ValidProductReportSnapshot(*r.Current))
}

func reportResponse[T any](w http.ResponseWriter, raw []byte, err error, valid func(T) bool) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "403":
		httpapi.WriteError(w, 403)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var result T
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	if !json.Valid(raw) || decoder.Decode(&result) != nil || !valid(result) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}

func (a Catalog) ListOperatorProductReports(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorProductReportsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if len(r.URL.Query()["before"]) > 1 || p.Before != nil && !httpapi.ValidSafeID(*p.Before) {
		httpapi.WriteError(w, 400)
		return
	}
	var before pgtype.Int8
	if p.Before != nil {
		before = pgtype.Int8{Int64: *p.Before, Valid: true}
	}
	raw, err := a.queries.ProductReportQueue(r.Context(), queries.ProductReportQueueParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeID: before})
	reportResponse(w, raw, err, func(page httpapi.ProductReportPage) bool {
		if page.Items == nil || len(page.Items) > 50 || page.More && len(page.Items) != 50 {
			return false
		}
		for i, e := range page.Items {
			if !httpapi.ValidSafeID(e.CaseId) || !httpapi.ValidProductReportSnapshot(e.Report) ||
				!httpapi.ValidTextField(e.Body, 1000) || e.CreatedAt.IsZero() || !reportVersion.MatchString(e.Version) ||
				e.Current != nil && !httpapi.ValidProductReportSnapshot(*e.Current) ||
				e.Review != nil && (!validProductReview(*e.Review) || e.Review.CaseId != e.CaseId) ||
				p.Before != nil && e.CaseId >= *p.Before || i > 0 && page.Items[i-1].CaseId <= e.CaseId {
				return false
			}
		}
		return true
	})
}

func (a Catalog) ReviewOperatorProductReport(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStringFields(r.Body, 8192, "requestId", "version", "decision", "reason")
	key, keyOK := httpapi.ParseCanonicalUUID(f["requestId"])
	if !ok || !keyOK || !reportVersion.MatchString(f["version"]) ||
		(f["decision"] != "confirmed" && f["decision"] != "no_change") || !httpapi.ValidTextField(f["reason"], 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReviewProductReport(r.Context(), queries.ReviewProductReportParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, RequestKey: pgtype.UUID{Bytes: key, Valid: true},
		Version: f["version"], Decision: f["decision"], Reason: f["reason"]})
	reportResponse(w, raw, err, func(result httpapi.ProductReportReview) bool {
		return validProductReview(result) && result.CaseId == id && result.Version == f["version"] &&
			string(result.Decision) == f["decision"] && result.Reason == f["reason"]
	})
}
