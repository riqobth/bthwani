package inventory

import (
	"encoding/json"
	"net/http"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type assemblyMovement struct {
	StockID  uuid.UUID `json:"stockId"`
	Kind     string    `json:"kind"`
	Quantity int32     `json:"quantity"`
	Before   int32     `json:"availableBefore"`
	After    int32     `json:"availableAfter"`
}
type assemblyReceipt struct {
	RequestID    uuid.UUID          `json:"requestId"`
	StoreID      int64              `json:"storeId"`
	RecipeID     uuid.UUID          `json:"recipeId"`
	OutputItemID int64              `json:"outputItemId"`
	Bundles      int32              `json:"bundles"`
	Movements    []assemblyMovement `json:"movements"`
}

func validAssemblyReceipt(v assemblyReceipt, store int64, request uuid.UUID) bool {
	if v.RequestID != request || request == uuid.Nil || v.StoreID != store || v.RecipeID == uuid.Nil ||
		!httpapi.ValidSafeID(v.OutputItemID) || v.Bundles < 1 || v.Bundles > 10000 || len(v.Movements) < 2 || len(v.Movements) > 51 {
		return false
	}
	seen := map[uuid.UUID]bool{}
	incoming := 0
	for _, m := range v.Movements {
		if m.StockID == uuid.Nil || seen[m.StockID] || m.Quantity < 1 || m.Before < 0 || m.After < 0 {
			return false
		}
		seen[m.StockID] = true
		switch m.Kind {
		case "assembly_in":
			if m.Quantity != v.Bundles || int64(m.After)-int64(m.Before) != int64(m.Quantity) {
				return false
			}
			incoming++
		case "assembly_out":
			if int64(m.Before)-int64(m.After) != int64(m.Quantity) {
				return false
			}
		default:
			return false
		}
	}
	return incoming == 1
}
func writeAssembly(w http.ResponseWriter, raw []byte, store int64, request uuid.UUID, expected *assemblyReceipt) {
	var out assemblyReceipt
	if json.Unmarshal(raw, &out) != nil || !validAssemblyReceipt(out, store, request) ||
		(expected != nil && (out.RecipeID != expected.RecipeID || out.OutputItemID != expected.OutputItemID || out.Bundles != expected.Bundles)) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
func (a Inventory) AssembleStoreBundle(w http.ResponseWriter, r *http.Request, store int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 1024, "requestId", "recipeId", "outputItemId", "bundles")
	request, rok := stockUUID(f["requestId"])
	recipe, pok := stockUUID(f["recipeId"])
	output, ook := httpapi.ParseStrictInt64(f["outputItemId"], 1, 9007199254740991)
	bundles, bok := httpapi.ParseStrictInt32(f["bundles"], 1, 10000)
	if !ok || !rok || !pok || !ook || !bok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.AssembleBundle(r.Context(), queries.AssembleBundleParams{Subject: bundleUUID(subject), TargetStore: store,
		RequestKey: bundleUUID(request), Recipe: bundleUUID(recipe), OutputItem: output, Bundles: bundles})
	if !purchaseStatus(w, raw, err) {
		return
	}
	writeAssembly(w, raw, store, request, &assemblyReceipt{RecipeID: recipe, OutputItemID: output, Bundles: bundles})
}
func (a Inventory) GetStoreBundleAssembly(w http.ResponseWriter, r *http.Request, store int64, request uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || request == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OwnerBundleAssembly(r.Context(), queries.OwnerBundleAssemblyParams{Subject: bundleUUID(subject), TargetStore: store, RequestKey: bundleUUID(request)})
	if !purchaseStatus(w, raw, err) {
		return
	}
	writeAssembly(w, raw, store, request, nil)
}
