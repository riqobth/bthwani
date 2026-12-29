package catalog

import (
	"errors"
	"math"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Catalog) readOfferPurchaseLimit(w http.ResponseWriter, r *http.Request, subject [16]byte, id, itemID int64) (httpapi.OfferPurchaseLimit, bool) {
	var result httpapi.OfferPurchaseLimit
	row, err := a.queries.GetOfferPurchaseLimit(r.Context(), queries.GetOfferPurchaseLimitParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id, ItemID: itemID,
	})
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		httpapi.WriteError(w, 404)
	case err != nil:
		httpapi.WriteError(w, 503)
	case row.Revision < 1 || !httpapi.ValidTextField(row.Unit, 40) || row.PurchaseLimit.Valid && row.PurchaseLimit.Int32 < 1:
		httpapi.WriteError(w, 503)
	default:
		result = httpapi.OfferPurchaseLimit{StoreId: row.StoreID, ItemId: row.ID, Revision: strconv.FormatInt(row.Revision, 10), Unit: row.Unit}
		if row.PurchaseLimit.Valid {
			value := row.PurchaseLimit.Int32
			result.Limit = &value
		}
		return result, true
	}
	return result, false
}

func (a Catalog) GetOfferPurchaseLimit(w http.ResponseWriter, r *http.Request, id, itemID int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(itemID) {
		httpapi.WriteError(w, 400)
		return
	}
	if result, ok := a.readOfferPurchaseLimit(w, r, subject, id, itemID); ok {
		httpapi.WriteJSON(w, 200, result)
	}
}

func (a Catalog) SetOfferPurchaseLimit(w http.ResponseWriter, r *http.Request, id, itemID int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(itemID) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeNullableObjectFields(r.Body, 1024, []string{"limit"}, "limit", "revision")
	revision, _ := fields["revision"].(string)
	expected, err := strconv.ParseInt(revision, 10, 64)
	var limit pgtype.Int4
	if fields["limit"] != nil {
		n, valid := httpapi.ParseStrictInt64(fields["limit"], 1, 2147483647)
		if !valid || n < 1 || n > math.MaxInt32 {
			httpapi.WriteError(w, 400)
			return
		}
		limit = pgtype.Int4{Int32: int32(n), Valid: true}
	}
	if !ok || err != nil || expected < 1 || strconv.FormatInt(expected, 10) != revision {
		httpapi.WriteError(w, 400)
		return
	}
	next, err := a.queries.SetOfferPurchaseLimit(r.Context(), queries.SetOfferPurchaseLimitParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id, ItemID: itemID, Expected: expected, Maximum: limit,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == 0:
		httpapi.WriteError(w, 404)
	case next == -2:
		httpapi.WriteError(w, 400)
	case next < 0:
		httpapi.WriteError(w, 409)
	default:
		result, ok := a.readOfferPurchaseLimit(w, r, subject, id, itemID)
		if !ok {
			return
		}
		if result.Revision != strconv.FormatInt(next, 10) || (result.Limit == nil) != !limit.Valid ||
			result.Limit != nil && *result.Limit != limit.Int32 {
			httpapi.WriteError(w, 409)
			return
		}
		httpapi.WriteJSON(w, 200, result)
	}
}
