package catalog

import "github.com/riqobth/bthwani/backend/internal/transport/httpapi"

func validCatalogOfferIdentity(i httpapi.CatalogOfferIdentity) bool {
	return httpapi.ValidSafeID(i.ProductId) && httpapi.ValidSafeID(i.VariantId) &&
		i.Title != "" && i.Label != "" && i.Unit != "" &&
		httpapi.ValidTextField(i.Title, 120) && httpapi.ValidTextField(i.Label, 120) &&
		httpapi.ValidTextField(i.Unit, 40)
}
