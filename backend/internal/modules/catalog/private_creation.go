package catalog

import (
	"encoding/json"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// The Catalogue owner checks current scope and reads original creation input;
// no mutable stock or offer projection is used as historical evidence.
func (a Catalog) GetStoreItemCreationReceipt(w http.ResponseWriter, r *http.Request, id int64, requestId uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || requestId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetOwnerPrivateCreation(r.Context(), catalogqueries.GetOwnerPrivateCreationParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, RequestKey: pgtype.UUID{Bytes: requestId, Valid: true},
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var receipt httpapi.CatalogItemCreationReceipt
	if err := json.Unmarshal(raw, &receipt); err != nil || receipt.StoreId != id || receipt.RequestId != requestId || !httpapi.ValidSafeID(receipt.ItemId) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, receipt)
}
