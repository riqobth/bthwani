package catalog

import (
	"encoding/json"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type bundlePublication struct {
	RecipeID  uuid.UUID `json:"recipeId"`
	Published bool      `json:"published"`
	Revision  int32     `json:"revision"`
}
type bundlePublicationReceipt struct {
	RecipeID  uuid.UUID `json:"recipeId"`
	RequestID uuid.UUID `json:"requestId"`
	Published bool      `json:"published"`
	Revision  int32     `json:"revision"`
}

func bundleUUID(id uuid.UUID) pgtype.UUID { return pgtype.UUID{Bytes: id, Valid: true} }
func (a Catalog) GetStoreBundlePublication(w http.ResponseWriter, r *http.Request, store int64, recipe uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || recipe == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.BundlePublication(r.Context(), queries.BundlePublicationParams{Subject: bundleUUID(subject), TargetStore: store, Recipe: bundleUUID(recipe)})
	if !writeBundleStatus(w, raw, err) {
		return
	}
	var out bundlePublication
	if json.Unmarshal(raw, &out) != nil || out.RecipeID != recipe || out.Revision < 0 || (out.Revision == 0 && out.Published) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
func (a Catalog) SetStoreBundlePublication(w http.ResponseWriter, r *http.Request, store int64, recipe uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || recipe == uuid.Nil || r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 1024, "requestId", "expectedRevision", "published")
	request, rok := httpapi.ParseCanonicalUUID(f["requestId"])
	expected, eok := httpapi.ParseStrictInt32(f["expectedRevision"], 0, 2147483646)
	desired, dok := f["published"].(bool)
	if !ok || !rok || !eok || !dok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SetBundlePublication(r.Context(), queries.SetBundlePublicationParams{
		Subject: bundleUUID(subject), TargetStore: store, Recipe: bundleUUID(recipe), RequestKey: bundleUUID(request), Expected: expected, Desired: desired})
	if !writeBundleStatus(w, raw, err) {
		return
	}
	var out bundlePublicationReceipt
	if json.Unmarshal(raw, &out) != nil || out.RecipeID != recipe || out.RequestID != request || out.Published != desired || out.Revision != expected+1 {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}

type bundleStockSnapshotOffer struct {
	ID            int64  `json:"id"`
	StoreID       int64  `json:"storeId"`
	Title         string `json:"title"`
	Unit          string `json:"unit"`
	Price         int64  `json:"priceMinor"`
	Currency      string `json:"currency"`
	Stock         int32  `json:"stockQty"`
	PurchaseLimit *int32 `json:"purchaseLimit"`
}
type bundleStockSnapshot struct {
	ID         uuid.UUID `json:"id"`
	Name       string    `json:"name"`
	Max        int32     `json:"maxBundles"`
	Components []struct {
		Quantity int32                    `json:"quantity"`
		Offer    bundleStockSnapshotOffer `json:"offer"`
	} `json:"components"`
}

type publicBundleComponent struct {
	Quantity int32                     `json:"quantity"`
	Offer    httpapi.PublicCatalogItem `json:"offer"`
}
type publicBundleResponse struct {
	ID         uuid.UUID               `json:"id"`
	Name       string                  `json:"name"`
	Components []publicBundleComponent `json:"components"`
}

func validPublicBundle(v bundleStockSnapshot, store int64) bool {
	if v.ID == uuid.Nil || v.Name == "" || !httpapi.ValidTextField(v.Name, 120) || v.Max < 1 || len(v.Components) < 1 || len(v.Components) > 50 {
		return false
	}
	var previous int64
	currency := ""
	for _, c := range v.Components {
		o := c.Offer
		if !httpapi.ValidSafeID(o.ID) || o.ID <= previous || o.StoreID != store || o.Title == "" || !httpapi.ValidTextField(o.Title, 120) ||
			o.Unit == "" || !httpapi.ValidTextField(o.Unit, 40) || o.Price < 0 || o.Price > 9007199254740991 ||
			!httpapi.ValidCurrencyCodeSyntax(o.Currency) || o.Stock < 1 || c.Quantity < 1 || c.Quantity > 10000 ||
			int64(v.Max)*int64(c.Quantity) > int64(o.Stock) || (o.PurchaseLimit != nil && (*o.PurchaseLimit < 1 || int64(v.Max)*int64(c.Quantity) > int64(*o.PurchaseLimit))) || (currency != "" && currency != o.Currency) {
			return false
		}
		previous = o.ID
		currency = o.Currency
	}
	return true
}
func (a Catalog) ListPublicStoreBundleRecipes(w http.ResponseWriter, r *http.Request, store int64, params httpapi.ListPublicStoreBundleRecipesParams) {
	if !httpapi.ValidSafeID(store) || (params.After != nil && *params.After == uuid.Nil) {
		httpapi.WriteError(w, 400)
		return
	}
	var after pgtype.UUID
	var previous uuid.UUID
	if params.After != nil {
		previous = *params.After
		after = bundleUUID(previous)
	}
	raw, err := a.queries.PublicBundleRecipes(r.Context(), queries.PublicBundleRecipesParams{TargetStore: store, AfterID: after})
	if !writeBundleStatus(w, raw, err) {
		return
	}
	var out []bundleStockSnapshot
	if json.Unmarshal(raw, &out) != nil || out == nil || len(out) > 24 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, v := range out {
		if !validPublicBundle(v, store) || v.ID.String() <= previous.String() {
			httpapi.WriteError(w, 503)
			return
		}
		previous = v.ID
	}
	public := make([]publicBundleResponse, 0, len(out))
	for _, bundle := range out {
		response := publicBundleResponse{ID: bundle.ID, Name: bundle.Name, Components: make([]publicBundleComponent, 0, len(bundle.Components))}
		for _, component := range bundle.Components {
			offer := component.Offer
			response.Components = append(response.Components, publicBundleComponent{Quantity: component.Quantity, Offer: httpapi.PublicCatalogItem{
				Id: offer.ID, StoreId: offer.StoreID, Title: offer.Title, Unit: offer.Unit,
				PriceMinor: offer.Price, Currency: offer.Currency, PurchaseLimit: offer.PurchaseLimit, CentralPickup: offer.Stock > 0, PickupBranchIds: []uuid.UUID{},
			}})
		}
		public = append(public, response)
	}
	httpapi.WriteJSON(w, 200, public)
}
