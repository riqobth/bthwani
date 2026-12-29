package catalog

import (
	"bytes"
	"encoding/json"
	"net/http"

	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type smartCollectionRawItem struct {
	Entry struct {
		Kind  string          `json:"kind"`
		Offer json.RawMessage `json:"offer"`
	} `json:"entry"`
	Discount *httpapi.SmartCollectionDiscount `json:"discount"`
}

type smartCollectionRawResponse struct {
	StoreID       int64                      `json:"storeId"`
	CollectionKey httpapi.SmartCollectionKey `json:"collectionKey"`
	TitleAr       string                     `json:"titleAr"`
	Items         []smartCollectionRawItem   `json:"items"`
}

func (a Catalog) GetStoreSmartCollection(w http.ResponseWriter, r *http.Request, id int64, collectionKey httpapi.SmartCollectionKey, params httpapi.GetStoreSmartCollectionParams) {
	w.Header().Set("Cache-Control", "no-store")
	if !httpapi.ValidSafeID(id) || !collectionKey.Valid() || len(r.URL.Query()["limit"]) > 1 {
		httpapi.WriteError(w, 400)
		return
	}
	limit := int32(12)
	if params.Limit != nil {
		limit = *params.Limit
	}
	if limit < 1 || limit > 24 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublicSmartCollection(r.Context(), catalogqueries.PublicSmartCollectionParams{
		Target:        id,
		CollectionKey: string(collectionKey),
		PageLimit:     limit,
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
	}
	var decoded smartCollectionRawResponse
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	if !json.Valid(raw) || dec.Decode(&decoded) != nil ||
		decoded.StoreID != id || decoded.CollectionKey != collectionKey ||
		decoded.Items == nil || len(decoded.Items) > int(limit) {
		httpapi.WriteError(w, 503)
		return
	}
	items := make([]httpapi.SmartCollectionItem, 0, len(decoded.Items))
	for _, entry := range decoded.Items {
		var public httpapi.PublicOfferComplement
		switch entry.Entry.Kind {
		case "fixed":
			var offer stockSnapshotOffer
			if json.Unmarshal(entry.Entry.Offer, &offer) != nil || offer.StoreId != id || !httpapi.ValidSafeID(offer.Id) ||
				public.FromPublicOfferComplement0(httpapi.PublicOfferComplement0{Kind: "fixed", Offer: offer.public()}) != nil {
				httpapi.WriteError(w, 503)
				return
			}
		case "measured":
			var offer measuredStockSnapshot
			if json.Unmarshal(entry.Entry.Offer, &offer) != nil || offer.StoreId != id || !httpapi.ValidSafeID(offer.ItemId) ||
				public.FromPublicOfferComplement1(httpapi.PublicOfferComplement1{Kind: "measured", Offer: offer.public()}) != nil {
				httpapi.WriteError(w, 503)
				return
			}
		default:
			httpapi.WriteError(w, 503)
			return
		}
		items = append(items, httpapi.SmartCollectionItem{Entry: public, Discount: entry.Discount})
	}
	httpapi.WriteJSON(w, 200, httpapi.SmartCollectionResponse{
		StoreId:       decoded.StoreID,
		CollectionKey: decoded.CollectionKey,
		TitleAr:       decoded.TitleAr,
		Items:         items,
	})
}
