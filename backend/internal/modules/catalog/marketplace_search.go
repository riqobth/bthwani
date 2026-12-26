package catalog

import (
	"encoding/json"
	"net/http"
	"strings"
	"unicode/utf8"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const (
	marketplaceSearchPageSize  = 24
	marketplaceSearchMaxOffset = 1000
)

func paginateRankedOffers(items []httpapi.PublicCatalogItem, query string, offset int) []httpapi.PublicCatalogItem {
	ranked := rankOffers(items, query)
	if offset >= len(ranked) {
		return []httpapi.PublicCatalogItem{}
	}
	end := offset + marketplaceSearchPageSize
	if end > len(ranked) {
		end = len(ranked)
	}
	return ranked[offset:end]
}

// SearchMarketplaceOffers performs Arabic-aware relevance search across
// published marketplace stores, reusing rankOffers from offer_search.go.
func (a Catalog) SearchMarketplaceOffers(w http.ResponseWriter, r *http.Request, params httpapi.SearchMarketplaceOffersParams) {
	values := r.URL.Query()
	query := strings.TrimSpace(params.Q)
	if len(values["q"]) != 1 || len(values["offset"]) > 1 ||
		query == "" || utf8.RuneCountInString(query) > 120 ||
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
	raw, err := a.queries.MarketplacePublicOffers(r.Context())
	var offers []httpapi.PublicCatalogItem
	if err != nil || json.Unmarshal(raw, &offers) != nil || offers == nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, paginateRankedOffers(offers, query, int(offset)))
}
