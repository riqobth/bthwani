package catalog

import (
	"encoding/json"
	"net/http"
	"strings"
	"unicode/utf8"

	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const discoverySearchMaxOffset = 1000

func (a Catalog) SearchDiscoveryOffers(w http.ResponseWriter, r *http.Request, params httpapi.SearchDiscoveryOffersParams) {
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
	if offset < 0 || offset > discoverySearchMaxOffset {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.DiscoverySearchOffers(r.Context(), catalogqueries.DiscoverySearchOffersParams{
		Query: query, PageOffset: offset,
	})
	writeDiscoveryOffers(w, raw, err)
}

func (a Catalog) BrowseDiscoveryCategoryOffers(w http.ResponseWriter, r *http.Request, params httpapi.BrowseDiscoveryCategoryOffersParams) {
	offset := int64(0)
	if params.Offset != nil {
		offset = *params.Offset
	}
	values := r.URL.Query()
	if !httpapi.ValidSafeID(params.CategoryId) || offset < 0 || offset > discoverySearchMaxOffset ||
		len(values["categoryId"]) != 1 || len(values["offset"]) > 1 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.DiscoveryCategoryOffers(r.Context(), catalogqueries.DiscoveryCategoryOffersParams{
		CategoryID: params.CategoryId, PageOffset: offset,
	})
	writeDiscoveryOffers(w, raw, err)
}

// Decode each variant using its public contract so catalog categories retain
// required nullable fields when PostgreSQL omits them from the internal JSON.
func writeDiscoveryOffers(w http.ResponseWriter, raw []byte, readErr error) {
	var rows []json.RawMessage
	if readErr != nil || json.Unmarshal(raw, &rows) != nil || rows == nil {
		httpapi.WriteError(w, 503)
		return
	}
	offers := make([]httpapi.DiscoveryOffer, 0, len(rows))
	for _, row := range rows {
		var identity struct {
			ID     int64 `json:"id"`
			ItemID int64 `json:"itemId"`
		}
		var offer httpapi.DiscoveryOffer
		if json.Unmarshal(row, &identity) != nil {
			httpapi.WriteError(w, 503)
			return
		}
		switch {
		case httpapi.ValidSafeID(identity.ID) && identity.ItemID == 0:
			var item stockSnapshotOffer
			if json.Unmarshal(row, &item) != nil || offer.FromPublicCatalogItem(item.public()) != nil {
				httpapi.WriteError(w, 503)
				return
			}
		case httpapi.ValidSafeID(identity.ItemID) && identity.ID == 0:
			var item measuredStockSnapshot
			if json.Unmarshal(row, &item) != nil || offer.FromVariableOffer(item.public()) != nil {
				httpapi.WriteError(w, 503)
				return
			}
		default:
			httpapi.WriteError(w, 503)
			return
		}
		offers = append(offers, offer)
	}
	httpapi.WriteJSON(w, 200, offers)
}
