package commerce

import (
	"encoding/json"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Commerce) GetStoreOrderSummary(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreOrderSummary(r.Context(), queries.StoreOrderSummaryParams{
		StoreID: id, ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true},
	})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	var result httpapi.StoreOrderSummary
	if err != nil || json.Unmarshal(raw, &result) != nil || result.StoreId != id || result.AsOf.IsZero() ||
		result.Pending < 0 || result.Accepted < 0 || result.Ready < 0 ||
		result.Pending > 9007199254740991 || result.Accepted > 9007199254740991-result.Pending ||
		result.Ready > 9007199254740991-result.Pending-result.Accepted {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}
