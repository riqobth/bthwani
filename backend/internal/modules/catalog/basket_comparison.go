package catalog

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeBasketComparison(r *http.Request) (httpapi.BasketComparisonInput, bool) {
	var out httpapi.BasketComparisonInput
	if !httpapi.ValidJSONContentType(r) {
		return out, false
	}
	raw, err := io.ReadAll(io.LimitReader(r.Body, 16385))
	if err != nil || len(raw) > 16384 {
		return out, false
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(bytes.NewReader(raw), 16384, []string{"items"}, []string{"afterStoreId"})
	if !ok {
		return out, false
	}
	items, ok := fields["items"].([]any)
	if !ok || len(items) < 1 || len(items) > 50 {
		return out, false
	}
	if value, exists := fields["afterStoreId"]; exists {
		after, valid := httpapi.ParseStrictInt64(value, 1, maxBudgetMinor)
		if !valid {
			return out, false
		}
		out.AfterStoreId = &after
	}
	var envelope map[string]json.RawMessage
	var lines []json.RawMessage
	if json.Unmarshal(raw, &envelope) != nil || json.Unmarshal(envelope["items"], &lines) != nil {
		return out, false
	}
	seen := map[int64]bool{}
	for _, line := range lines {
		fields, ok := httpapi.DecodeObjectFields(bytes.NewReader(line), 512, "itemId", "quantity")
		if !ok {
			return out, false
		}
		id, validID := httpapi.ParseStrictInt64(fields["itemId"], 1, maxBudgetMinor)
		qty, validQty := httpapi.ParseStrictInt32(fields["quantity"], 1, 10000)
		if !validID || !validQty || seen[id] {
			return out, false
		}
		seen[id] = true
		out.Items = append(out.Items, httpapi.BudgetPreviewLine{ItemId: id, Quantity: int(qty)})
	}
	return out, true
}

type basketComparisonSnapshot struct {
	Source  []httpapi.PublicCatalogItem `json:"source"`
	Matches []struct {
		StoreID   int64  `json:"storeId"`
		StoreName string `json:"storeName"`
		Items     []struct {
			SourceID int64                     `json:"sourceId"`
			Offer    httpapi.PublicCatalogItem `json:"offer"`
		} `json:"items"`
	} `json:"matches"`
	NextAfter *int64 `json:"nextAfter"`
}

func compareBasketSnapshot(id, after int64, input httpapi.BasketComparisonInput, s basketComparisonSnapshot) (httpapi.BasketComparison, bool) {
	out := httpapi.BasketComparison{Source: s.Source, Stores: []httpapi.BasketComparisonStore{}, NextAfter: s.NextAfter}
	if len(s.Source) != len(input.Items) || len(s.Matches) > 24 {
		return out, false
	}
	quantities := map[int64]int64{}
	for _, line := range input.Items {
		quantities[line.ItemId] = int64(line.Quantity)
	}
	source := map[int64]httpapi.PublicCatalogItem{}
	for _, offer := range s.Source {
		qty, ok := quantities[offer.Id]
		if !ok || qty < 1 || offer.StoreId != id || int64(offer.StockQty) < qty || offer.PriceMinor < 0 || offer.PriceMinor > maxBudgetMinor/qty {
			return out, false
		}
		if _, dup := source[offer.Id]; dup {
			return out, false
		}
		source[offer.Id] = offer
		if out.Currency == "" {
			out.Currency = offer.Currency
		}
		amount := offer.PriceMinor * qty
		if offer.Currency != out.Currency || out.SourceSubtotalMinor > maxBudgetMinor-amount {
			return out, false
		}
		out.SourceSubtotalMinor += amount
	}
	previous := after
	for _, match := range s.Matches {
		if !httpapi.ValidSafeID(match.StoreID) || match.StoreID == id || match.StoreID <= previous || len(match.StoreName) == 0 || len(match.Items) != len(input.Items) {
			return out, false
		}
		previous = match.StoreID
		store := httpapi.BasketComparisonStore{StoreId: match.StoreID, StoreName: match.StoreName, Items: []httpapi.BasketComparisonItem{}}
		seen := map[int64]bool{}
		targets := map[int64]bool{}
		available := true
		for _, item := range match.Items {
			original, ok := source[item.SourceID]
			qty := quantities[item.SourceID]
			offer := item.Offer
			if !ok || seen[item.SourceID] || targets[offer.Id] || !httpapi.ValidSafeID(offer.Id) || offer.StoreId != match.StoreID ||
				offer.Unit != original.Unit || offer.Currency != out.Currency || offer.PriceMinor < 0 {
				return out, false
			}
			seen[item.SourceID] = true
			targets[offer.Id] = true
			if int64(offer.StockQty) < qty || offer.PriceMinor > maxBudgetMinor/qty {
				available = false
				continue
			}
			amount := offer.PriceMinor * qty
			if store.SubtotalMinor > maxBudgetMinor-amount {
				available = false
				continue
			}
			store.SubtotalMinor += amount
			store.Items = append(store.Items, httpapi.BasketComparisonItem{SourceItemId: item.SourceID, Offer: offer})
		}
		if available {
			out.Stores = append(out.Stores, store)
		}
	}
	if s.NextAfter != nil && (*s.NextAfter <= after || !httpapi.ValidSafeID(*s.NextAfter) || *s.NextAfter < previous) {
		return out, false
	}
	return out, true
}

func (a Catalog) CompareMarketplaceBasket(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	input, ok := decodeBasketComparison(r)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	after := int64(0)
	if input.AfterStoreId != nil {
		after = *input.AfterStoreId
	}
	ids := make([]int64, 0, len(input.Items))
	for _, line := range input.Items {
		ids = append(ids, line.ItemId)
	}
	raw, err := a.queries.MarketplaceBasketComparison(r.Context(), queries.MarketplaceBasketComparisonParams{SourceStore: id, Wanted: ids, AfterStore: after})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400", "404", "409":
		if string(raw) == "400" {
			httpapi.WriteError(w, 400)
		} else if string(raw) == "404" {
			httpapi.WriteError(w, 404)
		} else {
			httpapi.WriteError(w, 409)
		}
		return
	}
	var snapshot basketComparisonSnapshot
	if json.Unmarshal(raw, &snapshot) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	result, ok := compareBasketSnapshot(id, after, input, snapshot)
	if !ok {
		httpapi.WriteError(w, 409)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}
