package merchants

import (
	"encoding/json"
	"math"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type storePreparationEstimate struct {
	StoreID  int64  `json:"storeId"`
	Revision string `json:"revision"`
	Minutes  *int32 `json:"minutes"`
}

var preparationEstimateFields = []string{"storeId", "revision", "minutes"}
var nullablePreparationEstimateFields = map[string]bool{"minutes": true}

func preparationRevision(s string) (int64, bool) {
	n, ok := httpapi.ParseStrictInt64(json.Number(s), 0, 9007199254740991)
	return n, ok && strconv.FormatInt(n, 10) == s
}
func validPreparationEstimate(v storePreparationEstimate, id int64) bool {
	revision, ok := preparationRevision(v.Revision)
	return ok && v.StoreID == id && (v.Minutes == nil || revision > 0 && *v.Minutes > 0)
}
func writePreparationEstimate(w http.ResponseWriter, raw []byte, err error, id int64) {
	writeThresholdResult(w, raw, err, preparationEstimateFields, nullablePreparationEstimateFields,
		func(v storePreparationEstimate) bool { return validPreparationEstimate(v, id) })
}
func (a Merchants) GetStorePreparationEstimate(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.branchSubject(w, r, id)
	if !ok {
		return
	}
	if len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OwnerStorePreparationEstimate(r.Context(), queries.OwnerStorePreparationEstimateParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id})
	writePreparationEstimate(w, raw, err, id)
}
func (a Merchants) SaveStorePreparationEstimate(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.branchSubject(w, r, id)
	if !ok {
		return
	}
	if len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeNullableObjectFields(r.Body, 1024, []string{"minutes"}, "requestId", "revision", "minutes")
	key, keyOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	revision, _ := fields["revision"].(string)
	expected, revOK := preparationRevision(revision)
	var minutes pgtype.Int4
	if fields["minutes"] != nil {
		value, valid := httpapi.ParseStrictInt32(fields["minutes"], 1, math.MaxInt32)
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		minutes = pgtype.Int4{Int32: value, Valid: true}
	}
	if !ok || !keyOK || !revOK || expected >= 9007199254740991 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SaveStorePreparationEstimate(r.Context(), queries.SaveStorePreparationEstimateParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, RequestKey: pgtype.UUID{Bytes: key, Valid: true},
		Expected: expected, Minutes: minutes})
	value, status := decodeThresholdResponse(raw, err, preparationEstimateFields, nullablePreparationEstimateFields,
		func(v storePreparationEstimate) bool { return validPreparationEstimate(v, id) })
	if status != 200 {
		httpapi.WriteError(w, status)
		return
	}
	actual, _ := preparationRevision(value.Revision)
	if actual != expected+1 || (minutes.Valid != (value.Minutes != nil)) ||
		(minutes.Valid && *value.Minutes != minutes.Int32) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, value)
}
func (a Merchants) GetPublicStorePreparationEstimate(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublicStorePreparationEstimate(r.Context(), id)
	if err == nil && (len(raw) == 0 || string(raw) == "null") {
		httpapi.WriteError(w, 404)
		return
	}
	writePreparationEstimate(w, raw, err, id)
}
