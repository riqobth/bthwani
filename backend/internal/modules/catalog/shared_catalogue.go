package catalog

import (
	"encoding/json"
	"net/http"
	"strconv"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func sharedCatalogueResponse(w http.ResponseWriter, data []byte, err error) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(data) {
	case "", "null":
		httpapi.WriteError(w, 403)
	case "400":
		httpapi.WriteError(w, 400)
	case "404":
		httpapi.WriteError(w, 404)
	case "409":
		httpapi.WriteError(w, 409)
	default:
		if !json.Valid(data) {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, json.RawMessage(data))
	}
}

func (a Catalog) sharedCataloguePage(w http.ResponseWriter, r *http.Request, store int64, term string, after int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if store < 0 || (store != 0 && !httpapi.ValidSafeID(store)) || after < 0 || after > 9007199254740991 || len([]rune(term)) > 120 || strings.TrimSpace(term) != term {
		httpapi.WriteError(w, 400)
		return
	}
	var data []byte
	var err error
	sub := pgtype.UUID{Bytes: subject, Valid: true}
	if store == 0 {
		data, err = a.queries.OperatorSharedCatalogue(r.Context(), queries.OperatorSharedCatalogueParams{Subject: sub, Term: term, AfterID: after})
	} else {
		data, err = a.queries.StoreSharedCatalogue(r.Context(), queries.StoreSharedCatalogueParams{Subject: sub, TargetStore: store, Term: term, AfterID: after})
	}
	sharedCatalogueResponse(w, data, err)
}

func (a Catalog) ListOperatorSharedCatalogue(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorSharedCatalogueParams) {
	a.sharedCataloguePage(w, r, 0, p.Q, p.After)
}
func (a Catalog) ListStoreSharedCatalogue(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListStoreSharedCatalogueParams) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	a.sharedCataloguePage(w, r, id, p.Q, p.After)
}

func (a Catalog) ListOperatorSharedVariantStores(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListOperatorSharedVariantStoresParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || p.After < 0 || p.After > 9007199254740991 {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.SharedVariantStores(r.Context(), queries.SharedVariantStoresParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Variant: id, AfterID: p.After,
	})
	sharedCatalogueResponse(w, data, err)
}

func sharedRevision(v any) (int64, bool) {
	s, ok := v.(string)
	n, err := strconv.ParseInt(s, 10, 64)
	return n, ok && err == nil && n > 0 && strconv.FormatInt(n, 10) == s
}

func sharedAttributes(attrs map[string]any) ([]byte, bool) {
	if attrs == nil {
		return nil, false
	}
	for key, value := range attrs {
		if key == "" || !httpapi.ValidTextField(key, 120) {
			return nil, false
		}
		switch value.(type) {
		case string, float64, json.Number, bool:
		default:
			return nil, false
		}
	}
	raw, err := json.Marshal(attrs)
	return raw, err == nil && len(raw) <= 2048
}

func (a Catalog) saveSharedProduct(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) || id < 0 || (id != 0 && !httpapi.ValidSafeID(id)) {
		httpapi.WriteError(w, 400)
		return
	}
	names := []string{"title", "brand", "label", "attributes", "gtin"}
	if id != 0 {
		names = append(names, "revision")
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 8192, names...)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	title, t := fields["title"].(string)
	brand, b := fields["brand"].(string)
	label, l := fields["label"].(string)
	gtin, g := fields["gtin"].(string)
	attrs, at := fields["attributes"].(map[string]any)
	expected := int64(0)
	if id != 0 {
		expected, ok = sharedRevision(fields["revision"])
		if !ok {
			httpapi.WriteError(w, 400)
			return
		}
	}
	if !t || !b || !l || !g || !at || title == "" || !httpapi.ValidTextField(title, 120) ||
		!httpapi.ValidTextField(brand, 120) || label == "" || !httpapi.ValidTextField(label, 120) || (gtin != "" && !validGTIN(gtin)) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, valid := sharedAttributes(attrs)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.SaveSharedProduct(r.Context(), queries.SaveSharedProductParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Product: id, Expected: expected, Title: title, Brand: brand, Label: label, Attributes: raw, Gtin: gtin,
	})
	sharedCatalogueResponse(w, data, err)
}

func (a Catalog) UpdateOperatorSharedVariant(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 8192, "revision", "label", "attributes", "gtin")
	rev, valid := sharedRevision(fields["revision"])
	label, l := fields["label"].(string)
	code, c := fields["gtin"].(string)
	attrs, aok := fields["attributes"].(map[string]any)
	raw, attributesOK := sharedAttributes(attrs)
	if !ok || !valid || !l || label == "" || !httpapi.ValidTextField(label, 120) || !c ||
		(code != "" && !validGTIN(code)) || !aok || !attributesOK {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.UpdateSharedVariant(r.Context(), queries.UpdateSharedVariantParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Variant: id, Expected: rev,
		Label: label, Attributes: raw, Gtin: code,
	})
	sharedCatalogueResponse(w, data, err)
}
func (a Catalog) CreateOperatorSharedProduct(w http.ResponseWriter, r *http.Request) {
	a.saveSharedProduct(w, r, 0)
}
func (a Catalog) AddOperatorSharedVariant(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	a.saveSharedProduct(w, r, id)
}
func (a Catalog) UpdateOperatorSharedProduct(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStringFields(r.Body, 2048, "title", "brand", "revision")
	rev, valid := sharedRevision(fields["revision"])
	if !ok || !valid || fields["title"] == "" || !httpapi.ValidTextField(fields["title"], 120) || !httpapi.ValidTextField(fields["brand"], 120) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.UpdateSharedProduct(r.Context(), queries.UpdateSharedProductParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Product: id, Expected: rev, Title: fields["title"], Brand: fields["brand"],
	})
	sharedCatalogueResponse(w, data, err)
}
func (a Catalog) CreateStoreSharedCatalogueOffer(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "variantId", "unit", "priceMinor", "currency", "stockQty", "available")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	key, k := fields["requestId"].(string)
	request, err := uuid.Parse(key)
	variant, v := httpapi.ParseStrictInt64(fields["variantId"], 1, 9007199254740991)
	unit, u := fields["unit"].(string)
	price, p := httpapi.ParseStrictInt64(fields["priceMinor"], 0, 9007199254740991)
	currency, c := fields["currency"].(string)
	qty, q := httpapi.ParseStrictInt32(fields["stockQty"], 0, 2147483647)
	available, b := fields["available"].(bool)
	if !k || err != nil || len(key) != 36 || request == uuid.Nil || !v || !u || unit == "" || !httpapi.ValidTextField(unit, 40) ||
		!p || !c || !httpapi.ValidCurrencyCodeSyntax(currency) || !q || !b {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.CreateSharedCatalogueOffer(r.Context(), queries.CreateSharedCatalogueOfferParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, Variant: variant, RequestKey: pgtype.UUID{Bytes: request, Valid: true},
		Unit: unit, Price: price, Currency: currency, Quantity: qty, Available: available,
	})
	sharedCatalogueResponse(w, data, err)
}

func (a Catalog) ReviewOperatorSharedCatalogue(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 2048, "title", "brand", "label", "gtin", "excluded")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	title, t := fields["title"].(string)
	brand, b := fields["brand"].(string)
	label, l := fields["label"].(string)
	code, c := fields["gtin"].(string)
	excluded, e := httpapi.ParseStrictInt64(fields["excluded"], 0, 9007199254740991)
	if !t || title == "" || !httpapi.ValidTextField(title, 120) || !b || !httpapi.ValidTextField(brand, 120) ||
		!l || !httpapi.ValidTextField(label, 120) || !c || (code != "" && !validGTIN(code)) || !e {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.ReviewSharedCatalogue(r.Context(), queries.ReviewSharedCatalogueParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Title: title, Brand: brand, Label: label, Gtin: code, Excluded: excluded,
	})
	sharedCatalogueResponse(w, data, err)
}

func (a Catalog) ListOperatorLegacyCatalogue(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorLegacyCatalogueParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if p.After < 0 || p.After > 9007199254740991 {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.OperatorLegacyCatalogue(r.Context(), queries.OperatorLegacyCatalogueParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, AfterID: p.After,
	})
	sharedCatalogueResponse(w, data, err)
}

func (a Catalog) OperatorLinkSharedIdentity(w http.ResponseWriter, r *http.Request, storeID, itemID int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(storeID) || !httpapi.ValidSafeID(itemID) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 1024, "variantId", "revision")
	variant, validID := httpapi.ParseStrictInt64(fields["variantId"], 1, 9007199254740991)
	revision, validRevision := sharedRevision(fields["revision"])
	if !ok || !validID || !validRevision {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.OperatorLinkSharedIdentity(r.Context(), queries.OperatorLinkSharedIdentityParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: storeID, TargetItem: itemID, Variant: variant, Expected: revision,
	})
	sharedCatalogueResponse(w, data, err)
}
