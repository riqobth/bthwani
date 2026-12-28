package inventory

import (
	"encoding/json"
	"net/http"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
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
	BranchID     *uuid.UUID         `json:"branchId,omitempty"`
	LotTrace     *assemblyLotTrace  `json:"lotTrace,omitempty"`
}
type assemblyLot struct {
	LotID     uuid.UUID `json:"lotId"`
	Code      string    `json:"code"`
	ExpiresOn string    `json:"expiresOn"`
}
type assemblyInputLot struct {
	assemblyLot
	StockID  uuid.UUID `json:"stockId"`
	Quantity int32     `json:"quantity"`
}
type assemblyLotTrace struct {
	Output assemblyLot        `json:"output"`
	Inputs []assemblyInputLot `json:"inputs"`
}

func validAssemblyLot(l assemblyLot) bool {
	_, dateOK := lotDate(l.ExpiresOn)
	return l.LotID != uuid.Nil && l.Code != "" && strings.TrimSpace(l.Code) == l.Code && httpapi.ValidTextField(l.Code, 80) && dateOK
}

func validAssemblyReceipt(v assemblyReceipt, store int64, request uuid.UUID) bool {
	if v.BranchID != nil && *v.BranchID == uuid.Nil {
		return false
	}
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
	if incoming != 1 {
		return false
	}
	if v.LotTrace == nil {
		return true
	}
	trace := v.LotTrace
	if !validAssemblyLot(trace.Output) || len(trace.Inputs) < 1 || len(trace.Inputs) > 100 {
		return false
	}
	quantities := map[uuid.UUID]int64{}
	lots := map[uuid.UUID]bool{trace.Output.LotID: true}
	earliest := ""
	for _, input := range trace.Inputs {
		if !validAssemblyLot(input.assemblyLot) || input.StockID == uuid.Nil || input.Quantity < 1 || lots[input.LotID] {
			return false
		}
		lots[input.LotID] = true
		quantities[input.StockID] += int64(input.Quantity)
		if earliest == "" || input.ExpiresOn < earliest {
			earliest = input.ExpiresOn
		}
	}
	for _, m := range v.Movements {
		if m.Kind == "assembly_out" {
			if quantities[m.StockID] != int64(m.Quantity) {
				return false
			}
			delete(quantities, m.StockID)
		}
	}
	return len(quantities) == 0 && earliest == trace.Output.ExpiresOn
}
func writeAssembly(w http.ResponseWriter, raw []byte, store int64, request uuid.UUID, expected *assemblyReceipt) {
	var out assemblyReceipt
	if json.Unmarshal(raw, &out) != nil || !validAssemblyReceipt(out, store, request) ||
		(expected != nil && (!sameAssemblyBranch(out.BranchID, expected.BranchID) || out.RecipeID != expected.RecipeID || out.OutputItemID != expected.OutputItemID || out.Bundles != expected.Bundles ||
			(expected.LotTrace == nil) != (out.LotTrace == nil) || (expected.LotTrace != nil && expected.LotTrace.Output.Code != out.LotTrace.Output.Code))) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
func sameAssemblyBranch(a, b *uuid.UUID) bool {
	return (a == nil && b == nil) || (a != nil && b != nil && *a == *b)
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
	f, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 1024, []string{"requestId", "recipeId", "outputItemId", "bundles"}, []string{"outputLotCode", "branchId"})
	request, rok := httpapi.ParseCanonicalUUID(f["requestId"])
	recipe, pok := httpapi.ParseCanonicalUUID(f["recipeId"])
	output, ook := httpapi.ParseStrictInt64(f["outputItemId"], 1, 9007199254740991)
	bundles, bok := httpapi.ParseStrictInt32(f["bundles"], 1, 10000)
	var code pgtype.Text
	var branch pgtype.UUID
	var expectedBranch *uuid.UUID
	if value, present := f["branchId"]; present {
		id, valid := httpapi.ParseCanonicalUUID(value)
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		branch = bundleUUID(id)
		expectedBranch = &id
	}
	var expectedTrace *assemblyLotTrace
	if value, present := f["outputLotCode"]; present {
		text, valid := value.(string)
		if !valid || text == "" || strings.TrimSpace(text) != text || !httpapi.ValidTextField(text, 80) {
			httpapi.WriteError(w, 400)
			return
		}
		code = pgtype.Text{String: text, Valid: true}
		expectedTrace = &assemblyLotTrace{Output: assemblyLot{Code: text}}
	}
	if !ok || !rok || !pok || !ook || !bok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.AssembleBundle(r.Context(), queries.AssembleBundleParams{Subject: bundleUUID(subject), TargetStore: store,
		RequestKey: bundleUUID(request), Recipe: bundleUUID(recipe), OutputItem: output, Bundles: bundles, OutputCode: code, Branch: branch})
	if !purchaseStatus(w, raw, err) {
		return
	}
	writeAssembly(w, raw, store, request, &assemblyReceipt{RecipeID: recipe, OutputItemID: output, Bundles: bundles, LotTrace: expectedTrace, BranchID: expectedBranch})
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
