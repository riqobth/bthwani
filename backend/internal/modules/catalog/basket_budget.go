package catalog

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const maxBudgetMinor int64 = 9007199254740991

func decodeBudgetPreview(r *http.Request) (httpapi.BudgetPreviewInput, bool) {
	var input httpapi.BudgetPreviewInput
	if !httpapi.ValidJSONContentType(r) {
		return input, false
	}
	raw, err := io.ReadAll(io.LimitReader(r.Body, 16385))
	if err != nil || len(raw) > 16384 {
		return input, false
	}
	fields, ok := httpapi.DecodeObjectFields(bytes.NewReader(raw), 16384, "currency", "budgetMinor", "items")
	if !ok {
		return input, false
	}
	currency, ok := fields["currency"].(string)
	budget, valid := httpapi.ParseStrictInt64(fields["budgetMinor"], 0, maxBudgetMinor)
	items, itemsOK := fields["items"].([]any)
	if !ok || !httpapi.ValidCurrencyCodeSyntax(currency) || !valid || !itemsOK || len(items) < 1 || len(items) > 50 {
		return input, false
	}
	// Decode each raw item separately to reject duplicate JSON keys at every level.
	var envelope map[string]json.RawMessage
	var lines []json.RawMessage
	if json.Unmarshal(raw, &envelope) != nil || json.Unmarshal(envelope["items"], &lines) != nil {
		return input, false
	}
	input.Currency = currency
	input.BudgetMinor = budget
	seen := map[int64]bool{}
	for _, line := range lines {
		fields, ok := httpapi.DecodeObjectFields(bytes.NewReader(line), 512, "itemId", "quantity")
		if !ok {
			return input, false
		}
		id, validID := httpapi.ParseStrictInt64(fields["itemId"], 1, maxBudgetMinor)
		qty, validQty := httpapi.ParseStrictInt32(fields["quantity"], 1, 10000)
		if !validID || !validQty || seen[id] {
			return input, false
		}
		seen[id] = true
		input.Items = append(input.Items, httpapi.BudgetPreviewLine{ItemId: id, Quantity: int(qty)})
	}
	return input, true
}

// Preview only current merchandise prices. Checkout separately revalidates
// eligibility, location, fees, discounts and stock at commitment.
func budgetPreview(input httpapi.BudgetPreviewInput, storeID int64, offers []httpapi.PublicCatalogItem) (httpapi.BudgetPreview, bool) {
	out := httpapi.BudgetPreview{Currency: input.Currency, Items: make([]httpapi.BudgetPreviewItem, 0, len(input.Items))}
	byID := make(map[int64]httpapi.PublicCatalogItem, len(offers))
	for _, offer := range offers {
		if offer.StoreId != storeID || !httpapi.ValidSafeID(offer.Id) {
			return out, false
		}
		if _, exists := byID[offer.Id]; exists {
			return out, false
		}
		byID[offer.Id] = offer
	}
	for _, line := range input.Items {
		offer, ok := byID[line.ItemId]
		if !ok || offer.Currency != input.Currency || line.Quantity < 1 || line.Quantity > 10000 ||
			int64(line.Quantity) > int64(offer.StockQty) || offer.PriceMinor < 0 ||
			offer.PriceMinor > maxBudgetMinor/int64(line.Quantity) {
			return out, false
		}
		amount := offer.PriceMinor * int64(line.Quantity)
		if out.SubtotalMinor > maxBudgetMinor-amount {
			return out, false
		}
		out.SubtotalMinor += amount
		out.Items = append(out.Items, httpapi.BudgetPreviewItem{ItemId: line.ItemId, Quantity: line.Quantity,
			Title: offer.Title, Unit: offer.Unit, PriceMinor: offer.PriceMinor})
	}
	out.RemainingMinor = input.BudgetMinor - out.SubtotalMinor
	return out, true
}

func (a Catalog) PreviewStoreBasketBudget(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	input, ok := decodeBudgetPreview(r)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	published, err := a.isPublishedStore(r.Context(), id)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if !published {
		httpapi.WriteError(w, 404)
		return
	}
	ids := make([]int64, 0, len(input.Items))
	for _, item := range input.Items {
		ids = append(ids, item.ItemId)
	}
	raw, err := a.queries.PublicCatalogueLookup(r.Context(), queries.PublicCatalogueLookupParams{
		TargetStore: id, Items: ids,
	})
	var offers []httpapi.PublicCatalogItem
	if err != nil || json.Unmarshal(raw, &offers) != nil || offers == nil {
		httpapi.WriteError(w, 503)
		return
	}
	result, ok := budgetPreview(input, id, offers)
	if !ok {
		httpapi.WriteError(w, 409)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}
