package commerce

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Commerce) GetCustomerOrderQualification(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.CustomerOrderQualification(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	var result struct {
		Count  *int  `json:"verifiedSuccessfulOrderCount"`
		Review *bool `json:"requiresReview"`
	}
	if err != nil || json.Unmarshal(raw, &result) != nil || result.Count == nil || result.Review == nil ||
		*result.Count < 0 || *result.Count > 3 {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, httpapi.OrderQualification{
		VerifiedSuccessfulOrderCount: *result.Count,
		RequiresReview:               *result.Review,
	})
}
