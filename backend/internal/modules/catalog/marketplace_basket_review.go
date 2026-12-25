package catalog

import (
	"encoding/json"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type basketReviewSnapshot struct {
	Source       []httpapi.PublicCatalogItem `json:"source"`
	Unidentified []int64                     `json:"unidentifiedSourceIds"`
	Matches      []struct {
		StoreID   int64  `json:"storeId"`
		StoreName string `json:"storeName"`
		Items     []struct {
			SourceID int64                      `json:"sourceId"`
			Status   string                     `json:"status"`
			Offer    *httpapi.PublicCatalogItem `json:"offer"`
		} `json:"items"`
	} `json:"matches"`
	NextAfter *int64 `json:"nextAfter"`
}

// Review exact public offers without assuming that a partial basket is a
// complete quote. Delivery, discounts and checkout eligibility are not priced.
func reviewMarketplaceBasket(id, after int64, input httpapi.BasketComparisonInput, snapshot basketReviewSnapshot) (httpapi.MarketplaceBasketReview, int) {
	out := httpapi.MarketplaceBasketReview{
		Source: snapshot.Source, UnidentifiedSourceIds: snapshot.Unidentified,
		Stores: []httpapi.MarketplaceBasketReviewStore{}, NextAfter: snapshot.NextAfter,
	}
	if snapshot.Unidentified == nil || snapshot.Matches == nil || len(snapshot.Matches) > 24 {
		return out, 503
	}
	source, ok := compareBasketSnapshot(id, after, input, basketComparisonSnapshot{Source: snapshot.Source})
	if !ok {
		return out, 409
	}
	out.Currency, out.SourceSubtotalMinor = source.Currency, source.SourceSubtotalMinor
	originals := make(map[int64]httpapi.PublicCatalogItem, len(source.Source))
	quantities := make(map[int64]int64, len(input.Items))
	for _, offer := range source.Source {
		originals[offer.Id] = offer
	}
	for _, line := range input.Items {
		quantities[line.ItemId] = int64(line.Quantity)
	}
	unidentified := map[int64]bool{}
	for _, sourceID := range snapshot.Unidentified {
		if _, exists := originals[sourceID]; !exists || unidentified[sourceID] {
			return out, 503
		}
		unidentified[sourceID] = true
	}
	previous := after
	for _, match := range snapshot.Matches {
		if !httpapi.ValidSafeID(match.StoreID) || match.StoreID == id || match.StoreID <= previous ||
			match.StoreName == "" || len(match.Items) != len(input.Items) {
			return out, 503
		}
		previous = match.StoreID
		store := httpapi.MarketplaceBasketReviewStore{StoreId: match.StoreID, StoreName: match.StoreName, Items: []httpapi.MarketplaceBasketReviewLine{}}
		seen, targets := map[int64]bool{}, map[int64]bool{}
		var subtotal int64
		matched := 0
		for _, item := range match.Items {
			original, exists := originals[item.SourceID]
			qty := quantities[item.SourceID]
			if !exists || qty < 1 || seen[item.SourceID] || (item.Status == "unidentified") != unidentified[item.SourceID] {
				return out, 503
			}
			seen[item.SourceID] = true
			line := httpapi.MarketplaceBasketReviewLine{SourceItemId: item.SourceID, Status: httpapi.MarketplaceBasketReviewLineStatus(item.Status)}
			switch item.Status {
			case "unidentified", "missing", "ambiguous":
				if item.Offer != nil {
					return out, 503
				}
			case "matched":
				offer := item.Offer
				if offer == nil || !httpapi.ValidSafeID(offer.Id) || targets[offer.Id] || offer.StoreId != match.StoreID ||
					offer.StockQty <= 0 || offer.PriceMinor < 0 || !httpapi.ValidCurrencyCodeSyntax(offer.Currency) {
					return out, 503
				}
				targets[offer.Id] = true
				line.Offer = offer
				switch {
				case offer.Unit != original.Unit || offer.Currency != out.Currency:
					line.Status = httpapi.MarketplaceBasketReviewLineStatusIncompatible
				case int64(offer.StockQty) < qty:
					line.Status = httpapi.MarketplaceBasketReviewLineStatusInsufficient
				default:
					if offer.PriceMinor > maxBudgetMinor/qty || subtotal > maxBudgetMinor-offer.PriceMinor*qty {
						return out, 409
					}
					subtotal += offer.PriceMinor * qty
					matched++
				}
			default:
				return out, 503
			}
			store.Items = append(store.Items, line)
		}
		if matched > 0 {
			store.MatchedSubtotalMinor = &subtotal
			if matched == len(input.Items) {
				store.SubtotalMinor = &subtotal
			}
		}
		out.Stores = append(out.Stores, store)
	}
	if out.NextAfter != nil && (len(out.Stores) != 24 || *out.NextAfter != previous || *out.NextAfter <= after) {
		return out, 503
	}
	return out, 200
}

func (a Catalog) ReviewMarketplaceBasket(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	input, ok := decodeBasketComparison(r)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	var after int64
	if input.AfterStoreId != nil {
		after = *input.AfterStoreId
	}
	ids := make([]int64, 0, len(input.Items))
	for _, item := range input.Items {
		ids = append(ids, item.ItemId)
	}
	raw, err := a.queries.MarketplaceBasketReview(r.Context(), queries.MarketplaceBasketReviewParams{
		SourceStore: id, Wanted: ids, AfterStore: after,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var snapshot basketReviewSnapshot
	if json.Unmarshal(raw, &snapshot) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	result, status := reviewMarketplaceBasket(id, after, input, snapshot)
	if status != 200 {
		httpapi.WriteError(w, status)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}
