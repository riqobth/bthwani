package catalog

import (
	"encoding/json"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Catalog) SearchMarketplaceBarcode(w http.ResponseWriter, r *http.Request, params httpapi.SearchMarketplaceBarcodeParams) {
	after := int64(0)
	if params.AfterId != nil {
		after = *params.AfterId
	}
	values := r.URL.Query()
	if !validGTIN(params.Gtin) || after < 0 || after > maxBudgetMinor || len(values["gtin"]) != 1 || len(values["afterId"]) > 1 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.MarketplaceBarcodeOffers(r.Context(), queries.MarketplaceBarcodeOffersParams{Code: params.Gtin, AfterID: after})
	var offers []httpapi.PublicCatalogItem
	if err != nil || json.Unmarshal(raw, &offers) != nil || offers == nil || len(offers) > 24 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, offer := range offers {
		if !httpapi.ValidSafeID(offer.Id) || offer.Id <= after || !httpapi.ValidSafeID(offer.StoreId) {
			httpapi.WriteError(w, 503)
			return
		}
		after = offer.Id
	}
	httpapi.WriteJSON(w, 200, offers)
}
