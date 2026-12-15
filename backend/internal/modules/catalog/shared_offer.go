package catalog

import (
	"io"
	"net/http"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeSharedOffer(body io.Reader) (httpapi.CreateSharedOfferInput, int64, bool) {
	var out httpapi.CreateSharedOfferInput
	fields, ok := httpapi.DecodeObjectFields(body, 8192, "requestId", "sourceRevision", "priceMinor", "currency", "available")
	if !ok {
		return out, 0, false
	}
	key, okKey := fields["requestId"].(string)
	requestID, err := uuid.Parse(key)
	revision, okRev := fields["sourceRevision"].(string)
	expected, revErr := strconv.ParseInt(revision, 10, 64)
	price, okPrice := httpapi.ParseStrictInt64(fields["priceMinor"], 1, 9007199254740991)
	currency, okCurrency := fields["currency"].(string)
	available, okAvail := fields["available"].(bool)
	if !okKey || err != nil || requestID == uuid.Nil || len(key) != 36 || !okRev || revErr != nil || expected < 1 || strconv.FormatInt(expected, 10) != revision || !okPrice || !okCurrency || !httpapi.ValidCurrencyCodeSyntax(currency) || !okAvail {
		return out, 0, false
	}
	return httpapi.CreateSharedOfferInput{RequestId: requestID, SourceRevision: revision, PriceMinor: price, Currency: currency, Available: available}, expected, true
}

func (a Catalog) CreateSharedStoreOffer(w http.ResponseWriter, r *http.Request, id int64, itemId int64, _ httpapi.CreateSharedStoreOfferParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(itemId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, expected, ok := decodeSharedOffer(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	result, err := a.queries.CreateSharedOffer(r.Context(), catalogqueries.CreateSharedOfferParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, TargetItem: itemId,
		RequestKey: pgtype.UUID{Bytes: input.RequestId, Valid: true}, Expected: expected,
		PriceMinor: input.PriceMinor, Currency: input.Currency, Available: input.Available,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case result == 0:
		httpapi.WriteError(w, 404)
	case result < 0:
		httpapi.WriteError(w, 409)
	default:
		httpapi.WriteJSON(w, 200, httpapi.SharedOfferReceipt{StoreId: id, SourceItemId: itemId, ItemId: result, RequestId: input.RequestId, SourceRevision: input.SourceRevision, PriceMinor: input.PriceMinor, Currency: input.Currency, Available: input.Available})
	}
}
