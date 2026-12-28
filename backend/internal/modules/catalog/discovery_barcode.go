package catalog

import (
	"encoding/json"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Catalog) SearchDiscoveryBarcode(w http.ResponseWriter, r *http.Request, params httpapi.SearchDiscoveryBarcodeParams) {
	after := int64(0)
	if params.AfterId != nil {
		after = *params.AfterId
	}
	values := r.URL.Query()
	if !validGTIN(params.Gtin) || after < 0 || after > maxBudgetMinor || len(values["gtin"]) != 1 || len(values["afterId"]) > 1 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.DiscoveryBarcodeOffers(r.Context(), queries.DiscoveryBarcodeOffersParams{Code: params.Gtin, AfterID: after})
	var offers []stockSnapshotOffer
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
	httpapi.WriteJSON(w, 200, publicOffers(offers))
}
