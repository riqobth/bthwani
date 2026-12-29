package finance

import (
	"encoding/json"
	"net/http"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// Referral records preserve the Support and Finance handoff without posting money.
type codReferral struct {
	OrderID   int64     `json:"orderId"`
	Revision  int       `json:"revision"`
	ActorID   int64     `json:"actorId"`
	RequestID uuid.UUID `json:"requestId"`
	Action    string    `json:"action"`
	Reason    string    `json:"reason"`
	CreatedAt time.Time `json:"createdAt"`
}

func validCodReferral(r codReferral, id int64) bool {
	return r.OrderID == id && httpapi.ValidSafeID(r.OrderID) && httpapi.ValidSafeID(r.ActorID) &&
		((r.Revision == 1 && r.Action == "refer_to_finance") || (r.Revision == 2 && r.Action == "finance_acknowledge")) &&
		r.RequestID != uuid.Nil && httpapi.ValidTextField(r.Reason, 1000) && !r.CreatedAt.IsZero()
}

func (a Finance) ListCodDiscrepancyReviews(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ListCodDiscrepancyReviews(r.Context(), queries.ListCodDiscrepancyReviewsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id,
	})
	respondCodJSON(w, raw, err, func(b []byte) bool {
		var rows []codReferral
		if json.Unmarshal(b, &rows) != nil || rows == nil || len(rows) > 2 {
			return false
		}
		for i, v := range rows {
			if !validCodReferral(v, id) || (i > 0 && rows[i-1].Revision != v.Revision+1) {
				return false
			}
		}
		return len(rows) == 0 || rows[len(rows)-1].Revision == 1
	})
}

func (a Finance) ReviewCodDiscrepancy(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 8192, "requestId", "expectedRevision", "action", "reason")
	key, keyOK := httpapi.ParseCanonicalUUID(f["requestId"])
	expected, expectedOK := httpapi.ParseStrictInt64(f["expectedRevision"], 0, 1)
	action, actionOK := f["action"].(string)
	reason, reasonOK := f["reason"].(string)
	if !ok || !keyOK || !expectedOK || !actionOK || !reasonOK || !httpapi.ValidTextField(reason, 1000) ||
		(action != "refer_to_finance" && action != "finance_acknowledge") {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReviewCodDiscrepancy(r.Context(), queries.ReviewCodDiscrepancyParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, RequestKey: pgtype.UUID{Bytes: key, Valid: true},
		Expected: int32(expected), Action: action, Reason: reason,
	})
	respondCodJSON(w, raw, err, func(b []byte) bool {
		var v codReferral
		return json.Unmarshal(b, &v) == nil && validCodReferral(v, id) && v.RequestID == key &&
			v.Revision == int(expected)+1 && v.Action == action && v.Reason == reason
	})
}
