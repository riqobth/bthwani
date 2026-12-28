package inventory

import (
	"encoding/json"
	"math"
	"net/http"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func reorderRevision(value string) (int64, bool) {
	n, err := strconv.ParseInt(value, 10, 64)
	return n, err == nil && n >= 0 && strconv.FormatInt(n, 10) == value
}

func validReorderLocation(v httpapi.ReorderLocation) bool {
	_, revision := reorderRevision(v.Revision)
	return v.StockId != uuid.Nil && (v.BranchId == nil || *v.BranchId != uuid.Nil) &&
		v.Name != "" && httpapi.ValidTextField(v.Name, 120) &&
		v.Unit != "" && httpapi.ValidTextField(v.Unit, 40) && v.AvailableQty >= 0 &&
		(v.Threshold == nil || *v.Threshold > 0) && revision
}

func (a Inventory) GetStoreItemReorderLocations(w http.ResponseWriter, r *http.Request, store, item int64, params httpapi.GetStoreItemReorderLocationsParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) ||
		len(r.URL.Query()["after"]) > 1 || (params.After != nil && *params.After == uuid.Nil) {
		httpapi.WriteError(w, 400)
		return
	}
	var after pgtype.UUID
	if params.After != nil {
		after = bundleUUID(*params.After)
	}
	raw, err := a.queries.OwnerReorderLocations(r.Context(), queries.OwnerReorderLocationsParams{
		Subject: bundleUUID(subject), StoreID: store, ItemID: item, AfterID: after,
	})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var page httpapi.ReorderLocations
	if json.Unmarshal(raw, &page) != nil || page.StoreId != store || page.ItemId != item ||
		!validReorderLocation(page.Central) || page.Central.BranchId != nil || page.Branches == nil || len(page.Branches) > 50 {
		httpapi.WriteError(w, 503)
		return
	}
	previous := ""
	if params.After != nil {
		previous = params.After.String()
	}
	for _, branch := range page.Branches {
		if !validReorderLocation(branch) || branch.BranchId == nil || branch.StockId.String() <= previous {
			httpapi.WriteError(w, 503)
			return
		}
		previous = branch.StockId.String()
	}
	if page.Next != nil && (len(page.Branches) != 50 || page.Next.String() != previous) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, page)
}

func writeReorderThreshold(w http.ResponseWriter, raw []byte, err error, store, item int64, stock uuid.UUID, input *httpapi.SetReorderThresholdInput) {
	if !purchaseStatus(w, raw, err) {
		return
	}
	var state httpapi.ReorderThresholdState
	if json.Unmarshal(raw, &state) != nil || state.StoreId != store || state.ItemId != item ||
		state.Location.StockId != stock || !validReorderLocation(state.Location) {
		httpapi.WriteError(w, 503)
		return
	}
	if input != nil && (state.Location.Unit != input.Unit ||
		(state.Location.Threshold == nil) != (input.Threshold == nil) ||
		(input.Threshold != nil && *state.Location.Threshold != *input.Threshold)) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, state)
}

func (a Inventory) GetStoreItemReorderThreshold(w http.ResponseWriter, r *http.Request, store, item int64, stock uuid.UUID) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || stock == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OwnerReorderThreshold(r.Context(), queries.OwnerReorderThresholdParams{
		Subject: bundleUUID(subject), StoreID: store, ItemID: item, StockID: bundleUUID(stock),
	})
	writeReorderThreshold(w, raw, err, store, item, stock, nil)
}

func (a Inventory) SetStoreItemReorderThreshold(w http.ResponseWriter, r *http.Request, store, item int64, stock uuid.UUID) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || stock == uuid.Nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeNullableObjectFields(r.Body, 4096, []string{"threshold"}, "revision", "unit", "threshold")
	revisionText, revOK := fields["revision"].(string)
	revision, validRevision := reorderRevision(revisionText)
	unit, unitOK := fields["unit"].(string)
	if !ok || !revOK || !validRevision || revision == math.MaxInt64 || !unitOK ||
		unit == "" || !httpapi.ValidTextField(unit, 40) {
		httpapi.WriteError(w, 400)
		return
	}
	var threshold pgtype.Int4
	var input httpapi.SetReorderThresholdInput
	input.Revision, input.Unit = revisionText, unit
	if fields["threshold"] != nil {
		n, valid := httpapi.ParseStrictInt64(fields["threshold"], 1, math.MaxInt32)
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		value := int32(n)
		threshold = pgtype.Int4{Int32: value, Valid: true}
		input.Threshold = &value
	}
	raw, err := a.queries.SetOwnerReorderThreshold(r.Context(), queries.SetOwnerReorderThresholdParams{
		Subject: bundleUUID(subject), StoreID: store, ItemID: item, StockID: bundleUUID(stock),
		Expected: revision, Unit: unit, Threshold: threshold,
	})
	writeReorderThreshold(w, raw, err, store, item, stock, &input)
}
