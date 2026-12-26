package catalog

import (
	"encoding/json"
	"net/http"
	"strings"
	"unicode/utf8"

	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const marketplaceSearchMaxOffset = 1000

func (a Catalog) SearchMarketplaceOffers(w http.ResponseWriter, r *http.Request, params httpapi.SearchMarketplaceOffersParams) {
	values := r.URL.Query()
	query := strings.TrimSpace(params.Q)
	if len(values["q"]) != 1 || len(values["offset"]) > 1 ||
		query == "" || !utf8.ValidString(query) || utf8.RuneCountInString(query) > 120 ||
		strings.ContainsAny(query, "\x00\x1f\r\n") {
		httpapi.WriteError(w, 400)
		return
	}
	offset := int64(0)
	if params.Offset != nil {
		offset = *params.Offset
	}
	if offset < 0 || offset > marketplaceSearchMaxOffset {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.MarketplaceSearchOffers(r.Context(), catalogqueries.MarketplaceSearchOffersParams{
		Query: query, PageOffset: offset,
	})
	var offers []httpapi.PublicCatalogItem
	if err != nil || json.Unmarshal(raw, &offers) != nil || offers == nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, offers)
}

func (a Catalog) BrowseMarketplaceCategoryOffers(w http.ResponseWriter, r *http.Request, params httpapi.BrowseMarketplaceCategoryOffersParams) {
	offset := int64(0)
	if params.Offset != nil {
		offset = *params.Offset
	}
	values := r.URL.Query()
	if !httpapi.ValidSafeID(params.CategoryId) || offset < 0 || offset > marketplaceSearchMaxOffset ||
		len(values["categoryId"]) != 1 || len(values["offset"]) > 1 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.MarketplaceCategoryOffers(r.Context(), catalogqueries.MarketplaceCategoryOffersParams{
		CategoryID: params.CategoryId, PageOffset: offset,
	})
	var offers []httpapi.PublicCatalogItem
	if err != nil || json.Unmarshal(raw, &offers) != nil || offers == nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, offers)
}
