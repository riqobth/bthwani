package catalog

import (
	"encoding/json"
	"errors"
	"net/http"
	"reflect"
	"strconv"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Catalog) readOfferHours(w http.ResponseWriter, r *http.Request, subject [16]byte, id, itemID int64) (httpapi.OfferHours, bool) {
	var result httpapi.OfferHours
	row, err := a.queries.GetOfferHours(r.Context(), queries.GetOfferHoursParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id, ItemID: itemID,
	})
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		httpapi.WriteError(w, 404)
	case err != nil || row.Revision < 1:
		httpapi.WriteError(w, 503)
	default:
		result = httpapi.OfferHours{StoreId: row.StoreID, ItemId: row.ID, Revision: strconv.FormatInt(row.Revision, 10)}
		if row.OrderingHours != nil {
			var hours httpapi.WeeklyHours
			if json.Unmarshal(row.OrderingHours, &hours) != nil || len(hours) != 7 {
				httpapi.WriteError(w, 503)
				return result, false
			}
			result.OrderingHours = &hours
		}
		return result, true
	}
	return result, false
}

func (a Catalog) GetOfferHours(w http.ResponseWriter, r *http.Request, id, itemID int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(itemID) {
		httpapi.WriteError(w, 400)
		return
	}
	if result, ok := a.readOfferHours(w, r, subject, id, itemID); ok {
		httpapi.WriteJSON(w, 200, result)
	}
}

func (a Catalog) SetOfferHours(w http.ResponseWriter, r *http.Request, id, itemID int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(itemID) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeNullableObjectFields(r.Body, 32768, []string{"orderingHours"}, "orderingHours", "revision")
	revision, _ := fields["revision"].(string)
	expected, err := strconv.ParseInt(revision, 10, 64)
	if !ok || err != nil || expected < 1 || strconv.FormatInt(expected, 10) != revision {
		httpapi.WriteError(w, 400)
		return
	}
	var raw []byte
	var hours *httpapi.WeeklyHours
	if fields["orderingHours"] != nil {
		raw, err = json.Marshal(fields["orderingHours"])
		if err != nil || json.Unmarshal(raw, &hours) != nil || hours == nil {
			httpapi.WriteError(w, 400)
			return
		}
	}
	next, err := a.queries.SetOfferHours(r.Context(), queries.SetOfferHoursParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id, ItemID: itemID, Expected: expected, Hours: raw,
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
		result, ok := a.readOfferHours(w, r, subject, id, itemID)
		if !ok {
			return
		}
		if result.Revision != strconv.FormatInt(next, 10) || !reflect.DeepEqual(result.OrderingHours, hours) {
			httpapi.WriteError(w, 409)
			return
		}
		httpapi.WriteJSON(w, 200, result)
	}
}
