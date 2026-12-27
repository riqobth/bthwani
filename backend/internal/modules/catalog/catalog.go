package catalog

import (
	"encoding/json"
	"errors"
	"io"
	"math"
	"net/http"
	"strconv"
	"strings"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validCatalogFields(fields map[string]any) (title, unit, currency string, priceMinor int64, stockQty int32, available bool, ok bool) {
	t, okT := fields["title"].(string)
	u, okU := fields["unit"].(string)
	c, okC := fields["currency"].(string)
	avail, okA := fields["available"].(bool)
	price, okP := httpapi.ParseStrictInt64(fields["priceMinor"], 0, 9007199254740991)
	stock, okS := httpapi.ParseStrictInt32(fields["stockQty"], 0, math.MaxInt32)
	if !okT || !okU || !okC || !okA || !okP || !okS {
		return "", "", "", 0, 0, false, false
	}
	if t == "" || !httpapi.ValidTextField(t, 120) || u == "" || !httpapi.ValidTextField(u, 40) || !httpapi.ValidCurrencyCodeSyntax(c) {
		return "", "", "", 0, 0, false, false
	}
	return t, u, c, price, stock, avail, true
}

func decodeUpdateCatalogItem(body io.Reader) (httpapi.UpdateCatalogItemInput, int64, bool) {
	var out httpapi.UpdateCatalogItemInput
	fields, ok := httpapi.DecodeObjectFields(body, 8192, "title", "unit", "priceMinor", "currency", "stockQty", "available", "revision")
	if !ok {
		return out, 0, false
	}
	revStr, okRev := fields["revision"].(string)
	rev, err := strconv.ParseInt(revStr, 10, 64)
	if !okRev || err != nil || rev < 1 || strconv.FormatInt(rev, 10) != revStr {
		return out, 0, false
	}
	title, unit, currency, priceMinor, stockQty, available, ok := validCatalogFields(fields)
	if !ok {
		return out, 0, false
	}
	return httpapi.UpdateCatalogItemInput{
		Title:      title,
		Unit:       unit,
		PriceMinor: priceMinor,
		Currency:   currency,
		StockQty:   stockQty,
		Available:  available,
		Revision:   revStr,
	}, rev, true
}

// StockAttention reports the catalogue's existing stock review condition.
func StockAttention(available bool, stockQty int32) *httpapi.CatalogItemStockAttention {
	var attention *httpapi.CatalogItemStockAttention
	if available && stockQty <= 3 {
		value := httpapi.CatalogItemStockAttentionLow
		if stockQty == 0 {
			value = httpapi.CatalogItemStockAttentionEmpty
		}
		attention = &value
	}
	return attention
}

func catalogItemFromOwner(id, storeID int64, title, unit string, priceMinor int64, currency string, stockQty int32, available bool, revision int64) httpapi.CatalogItem {
	return httpapi.CatalogItem{
		StockAttention: StockAttention(available, stockQty),
		Id:             id,
		StoreId:        storeID,
		Title:          title,
		Unit:           unit,
		PriceMinor:     priceMinor,
		Currency:       currency,
		StockQty:       stockQty,
		Available:      available,
		Revision:       strconv.FormatInt(revision, 10),
	}
}

func withSharedIdentity(item httpapi.CatalogItem, shared pgtype.Int8) httpapi.CatalogItem {
	if shared.Valid {
		item.SharedVariantId = &shared.Int64
	}
	return item
}

func (a Catalog) ListStoreItems(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	owned, err := a.ownsStore(r.Context(), subject, id)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if !owned {
		httpapi.WriteError(w, 404)
		return
	}
	rows, err := a.queries.ListOwnerItems(r.Context(), catalogqueries.ListOwnerItemsParams{
		ProviderSubject: subj,
		StoreID:         id,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.CatalogItem, 0, len(rows))
	for _, v := range rows {
		if v.Title == "" {
			httpapi.WriteError(w, 503)
			return
		}
		out = append(out, withSharedIdentity(catalogItemFromOwner(v.ID, v.StoreID, v.Title, v.Unit, v.PriceMinor, v.Currency, v.StockQty, v.Available, v.Revision), v.SharedVariantID))
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Catalog) UpdateStoreItem(w http.ResponseWriter, r *http.Request, id int64, itemId int64, _ httpapi.UpdateStoreItemParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(itemId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, revision, ok := decodeUpdateCatalogItem(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	next, err := a.queries.UpdateCatalogItem(r.Context(), catalogqueries.UpdateCatalogItemParams{
		Subject:     subj,
		TargetStore: id,
		TargetItem:  itemId,
		Expected:    revision,
		Title:       input.Title,
		Unit:        input.Unit,
		PriceMinor:  input.PriceMinor,
		Currency:    input.Currency,
		StockQty:    input.StockQty,
		Available:   input.Available,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == 0:
		httpapi.WriteError(w, 404)
	case next < 0:
		httpapi.WriteError(w, 409)
	default:
		row, err := a.queries.GetOwnerItem(r.Context(), catalogqueries.GetOwnerItemParams{
			ProviderSubject: subj,
			StoreID:         id,
			ID:              itemId,
		})
		if errors.Is(err, pgx.ErrNoRows) {
			httpapi.WriteError(w, 404)
			return
		}
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		if row.Title == "" {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, withSharedIdentity(catalogItemFromOwner(row.ID, row.StoreID, row.Title, row.Unit, row.PriceMinor, row.Currency, row.StockQty, row.Available, row.Revision), row.SharedVariantID))
	}
}

func publicItemIDs(raw string) ([]int64, bool) {
	if len(raw) == 0 || len(raw) > 849 {
		return nil, false
	}
	parts := strings.Split(raw, ",")
	if len(parts) > 50 {
		return nil, false
	}
	ids := make([]int64, 0, len(parts))
	seen := make(map[int64]bool, len(parts))
	for _, part := range parts {
		id, err := strconv.ParseInt(part, 10, 64)
		if err != nil || !httpapi.ValidSafeID(id) || strconv.FormatInt(id, 10) != part || seen[id] {
			return nil, false
		}
		seen[id] = true
		ids = append(ids, id)
	}
	return ids, true
}

func (a Catalog) writePublicStoreCatalogue(w http.ResponseWriter, r *http.Request, store int64, items []httpapi.PublicCatalogItem) {
	if len(items) == 0 {
		httpapi.WriteJSON(w, 200, items)
		return
	}
	ids := make([]int64, len(items))
	for i, item := range items {
		ids[i] = item.Id
	}
	withOptions, err := a.queries.PublicOfferOptionIDs(r.Context(), catalogqueries.PublicOfferOptionIDsParams{
		TargetStore: store, Items: ids,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	flags := make(map[int64]bool, len(withOptions))
	for _, id := range withOptions {
		flags[id] = true
	}
	for i := range items {
		if flags[items[i].Id] {
			available := true
			items[i].HasOptions = &available
		}
	}
	httpapi.WriteJSON(w, 200, items)
}

func (a Catalog) ListPublicStoreItems(w http.ResponseWriter, r *http.Request, id int64, params httpapi.ListPublicStoreItemsParams) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	published, err := a.isPublishedStore(r.Context(), id)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if !published {
		httpapi.WriteError(w, 404)
		return
	}
	values := r.URL.Query()
	query := values.Get("q")
	if len(values["includePickupStock"]) > 1 || len(values["q"]) > 1 || len(values["afterId"]) > 1 || len(values["itemIds"]) > 1 || len(values["relatedTo"]) > 1 ||
		!utf8.ValidString(query) || strings.ContainsRune(query, '\x00') || utf8.RuneCountInString(query) > 120 {
		httpapi.WriteError(w, 400)
		return
	}
	if params.RelatedTo != nil {
		if !httpapi.ValidSafeID(*params.RelatedTo) || params.AfterId == nil ||
			*params.AfterId < 0 || *params.AfterId > 9007199254740991 ||
			params.IncludePickupStock == nil || !*params.IncludePickupStock ||
			strings.TrimSpace(query) != "" || values.Has("itemIds") {
			httpapi.WriteError(w, 400)
			return
		}
		raw, readErr := a.queries.PublicRelatedCatalogue(r.Context(), catalogqueries.PublicRelatedCatalogueParams{
			TargetStore: id, AnchorID: *params.RelatedTo, AfterID: *params.AfterId,
		})
		if readErr != nil {
			httpapi.WriteError(w, 503)
			return
		}
		if len(raw) == 0 || string(raw) == "null" {
			httpapi.WriteError(w, 404)
			return
		}
		var items []httpapi.PublicCatalogItem
		if json.Unmarshal(raw, &items) != nil || items == nil || len(items) > 24 {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, items)
		return
	}
	if itemIDs, present := values["itemIds"]; present {
		ids, valid := publicItemIDs(values.Get("itemIds"))
		if len(itemIDs) != 1 || !valid || params.IncludePickupStock == nil || !*params.IncludePickupStock ||
			params.AfterId != nil || strings.TrimSpace(query) != "" {
			httpapi.WriteError(w, 400)
			return
		}
		raw, readErr := a.queries.PublicCatalogueLookup(r.Context(), catalogqueries.PublicCatalogueLookupParams{
			TargetStore: id, Items: ids,
		})
		var items []httpapi.PublicCatalogItem
		if readErr != nil || json.Unmarshal(raw, &items) != nil || items == nil {
			httpapi.WriteError(w, 503)
			return
		}
		a.writePublicStoreCatalogue(w, r, id, items)
		return
	}
	if params.AfterId != nil {
		if *params.AfterId < 0 || *params.AfterId > 9007199254740991 ||
			params.IncludePickupStock == nil || !*params.IncludePickupStock || strings.TrimSpace(query) != "" {
			httpapi.WriteError(w, 400)
			return
		}
		raw, readErr := a.queries.PublicCataloguePage(r.Context(), catalogqueries.PublicCataloguePageParams{
			TargetStore: id, AfterID: *params.AfterId,
		})
		var items []httpapi.PublicCatalogItem
		if readErr != nil || json.Unmarshal(raw, &items) != nil || items == nil {
			httpapi.WriteError(w, 503)
			return
		}
		a.writePublicStoreCatalogue(w, r, id, items)
		return
	}
	if code, ok := publicGTINQuery(query); ok {
		pickup := params.IncludePickupStock != nil && *params.IncludePickupStock
		raw, readErr := a.queries.PublicGTINCatalogue(r.Context(), catalogqueries.PublicGTINCatalogueParams{
			TargetStore: id, Code: code, IncludePickup: pickup,
		})
		var items []httpapi.PublicCatalogItem
		if readErr != nil || json.Unmarshal(raw, &items) != nil || items == nil {
			httpapi.WriteError(w, 503)
			return
		}
		if len(items) > 0 || code[0] == '0' {
			a.writePublicStoreCatalogue(w, r, id, items)
			return
		}
		// A valid numeric item ID can also pass the GTIN checksum. Preserve
		// ordinary item-number search when no barcode is assigned.
	}
	pickup := params.IncludePickupStock != nil && *params.IncludePickupStock
	var raw []byte
	var readErr error
	if query = strings.TrimSpace(query); query != "" {
		raw, readErr = a.queries.SearchPublicStoreCatalogue(r.Context(), catalogqueries.SearchPublicStoreCatalogueParams{
			TargetStore: id, IncludePickup: pickup, Query: query,
		})
	} else if pickup {
		raw, readErr = a.queries.PublicCatalogueWithPickup(r.Context(), id)
	} else {
		raw, readErr = a.queries.PublicCentralCatalogue(r.Context(), id)
	}
	var items []httpapi.PublicCatalogItem
	if readErr != nil || json.Unmarshal(raw, &items) != nil || items == nil {
		httpapi.WriteError(w, 503)
		return
	}
	a.writePublicStoreCatalogue(w, r, id, items)
}
