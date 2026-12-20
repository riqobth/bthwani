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

	"github.com/google/uuid"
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

func decodeCreateCatalogItem(body io.Reader) (httpapi.CreateCatalogItemInput, bool) {
	var out httpapi.CreateCatalogItemInput
	fields, ok := httpapi.DecodeObjectFields(body, 8192, "requestId", "title", "unit", "priceMinor", "currency", "stockQty", "available")
	if !ok {
		return out, false
	}
	reqStr, okR := fields["requestId"].(string)
	reqID, err := uuid.Parse(reqStr)
	if !okR || err != nil || reqID == uuid.Nil || len(reqStr) != 36 {
		return out, false
	}
	title, unit, currency, priceMinor, stockQty, available, ok := validCatalogFields(fields)
	if !ok {
		return out, false
	}
	return httpapi.CreateCatalogItemInput{
		RequestId:  reqID,
		Title:      title,
		Unit:       unit,
		PriceMinor: priceMinor,
		Currency:   currency,
		StockQty:   stockQty,
		Available:  available,
	}, true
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

func catalogItemFromOwner(id, storeID int64, title, unit string, priceMinor int64, currency string, stockQty int32, available bool, revision int64) httpapi.CatalogItem {
	var attention *httpapi.CatalogItemStockAttention
	if available && stockQty <= 3 {
		value := httpapi.Low
		if stockQty == 0 {
			value = httpapi.Empty
		}
		attention = &value
	}
	return httpapi.CatalogItem{
		StockAttention: attention,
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

func (a Catalog) CreateStoreItem(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.CreateStoreItemParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, ok := decodeCreateCatalogItem(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	itemID, err := a.queries.CreateCatalogItem(r.Context(), catalogqueries.CreateCatalogItemParams{
		Subject:     subj,
		TargetStore: id,
		RequestKey:  pgtype.UUID{Bytes: input.RequestId, Valid: true},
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
	case itemID == 0:
		httpapi.WriteError(w, 404)
	case itemID < 0:
		httpapi.WriteError(w, 409)
	default:
		row, err := a.queries.GetOwnerItem(r.Context(), catalogqueries.GetOwnerItemParams{
			ProviderSubject: subj,
			StoreID:         id,
			ID:              itemID,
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
	if len(r.URL.Query()["includePickupStock"]) > 1 || len(r.URL.Query()["q"]) > 1 || len(r.URL.Query()["afterId"]) > 1 ||
		!utf8.ValidString(r.URL.Query().Get("q")) || utf8.RuneCountInString(r.URL.Query().Get("q")) > 120 {
		httpapi.WriteError(w, 400)
		return
	}
	query := r.URL.Query().Get("q")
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
		httpapi.WriteJSON(w, 200, items)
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
			httpapi.WriteJSON(w, 200, items)
			return
		}
		// A valid numeric item ID can also pass the GTIN checksum. Preserve
		// ordinary item-number search when no barcode is assigned.
	}
	if params.IncludePickupStock != nil && *params.IncludePickupStock {
		raw, readErr := a.queries.PublicCatalogueWithPickup(r.Context(), id)
		var items []httpapi.PublicCatalogItem
		if readErr != nil || json.Unmarshal(raw, &items) != nil || items == nil {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, rankOffers(items, query))
		return
	}
	rows, err := a.queries.ListPublicStoreItems(r.Context(), id)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.PublicCatalogItem, 0, len(rows))
	for _, v := range rows {
		if v.Title == "" {
			httpapi.WriteError(w, 503)
			return
		}
		out = append(out, httpapi.PublicCatalogItem{
			Id:         v.ID,
			StoreId:    v.StoreID,
			Title:      v.Title,
			Unit:       v.Unit,
			PriceMinor: v.PriceMinor,
			Currency:   v.Currency,
			StockQty:   v.StockQty,
		})
	}
	httpapi.WriteJSON(w, 200, rankOffers(out, query))
}
