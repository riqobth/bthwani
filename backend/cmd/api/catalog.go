package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"math"
	"mime"
	"net/http"
	"slices"
	"strconv"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	catalogqueries "github.com/riqobth/bthwani/backend/internal/modules/catalog/queries"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeObjectFields(body io.Reader, limit int, names ...string) (map[string]any, bool) {
	raw, err := io.ReadAll(io.LimitReader(body, int64(limit)+1))
	if err != nil || len(raw) > limit || !utf8.Valid(raw) {
		return nil, false
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.UseNumber()
	if token, err := dec.Token(); err != nil || token != json.Delim('{') {
		return nil, false
	}
	fields := make(map[string]any, len(names))
	for dec.More() {
		key, err := dec.Token()
		k, valid := key.(string)
		if err != nil || !valid || !slices.Contains(names, k) {
			return nil, false
		}
		if _, exists := fields[k]; exists {
			return nil, false
		}
		var val any
		if dec.Decode(&val) != nil || val == nil {
			return nil, false
		}
		fields[k] = val
	}
	if token, err := dec.Token(); err != nil || token != json.Delim('}') {
		return nil, false
	}
	if _, err := dec.Token(); err != io.EOF {
		return nil, false
	}
	return fields, len(fields) == len(names)
}

func isCanonicalDigits(s string) bool {
	if s == "" {
		return false
	}
	if len(s) > 1 && s[0] == '0' {
		return false
	}
	for i := 0; i < len(s); i++ {
		if s[i] < '0' || s[i] > '9' {
			return false
		}
	}
	return true
}

func parseStrictInt64(v any, minVal, maxVal int64) (int64, bool) {
	n, ok := v.(json.Number)
	if !ok {
		return 0, false
	}
	raw := n.String()
	if !isCanonicalDigits(raw) {
		return 0, false
	}
	parsed, err := strconv.ParseInt(raw, 10, 64)
	if err != nil || parsed < minVal || parsed > maxVal {
		return 0, false
	}
	return parsed, true
}

func parseStrictInt32(v any, minVal, maxVal int32) (int32, bool) {
	n, ok := v.(json.Number)
	if !ok {
		return 0, false
	}
	raw := n.String()
	if !isCanonicalDigits(raw) {
		return 0, false
	}
	parsed, err := strconv.ParseInt(raw, 10, 32)
	if err != nil || parsed < int64(minVal) || parsed > int64(maxVal) {
		return 0, false
	}
	return int32(parsed), true
}

func validCurrency(s string) bool {
	if len(s) != 3 {
		return false
	}
	for i := 0; i < 3; i++ {
		if s[i] < 'A' || s[i] > 'Z' {
			return false
		}
	}
	return true
}

func validCatalogFields(fields map[string]any) (title, unit, currency string, priceMinor int64, stockQty int32, available bool, ok bool) {
	t, okT := fields["title"].(string)
	u, okU := fields["unit"].(string)
	c, okC := fields["currency"].(string)
	avail, okA := fields["available"].(bool)
	price, okP := parseStrictInt64(fields["priceMinor"], 1, 9007199254740991)
	stock, okS := parseStrictInt32(fields["stockQty"], 0, math.MaxInt32)
	if !okT || !okU || !okC || !okA || !okP || !okS {
		return "", "", "", 0, 0, false, false
	}
	if t == "" || !validField(t, 120) || u == "" || !validField(u, 40) || !validCurrency(c) {
		return "", "", "", 0, 0, false, false
	}
	return t, u, c, price, stock, avail, true
}

func decodeCreateCatalogItem(body io.Reader) (httpapi.CreateCatalogItemInput, bool) {
	var out httpapi.CreateCatalogItemInput
	fields, ok := decodeObjectFields(body, 8192, "requestId", "title", "unit", "priceMinor", "currency", "stockQty", "available")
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
	fields, ok := decodeObjectFields(body, 8192, "title", "unit", "priceMinor", "currency", "stockQty", "available", "revision")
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
	return httpapi.CatalogItem{
		Id:         id,
		StoreId:    storeID,
		Title:      title,
		Unit:       unit,
		PriceMinor: priceMinor,
		Currency:   currency,
		StockQty:   stockQty,
		Available:  available,
		Revision:   strconv.FormatInt(revision, 10),
	}
}

func validID(id int64) bool {
	return id >= 1 && id <= 9007199254740991
}

func validJSONContentType(r *http.Request) bool {
	media, _, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
	return err == nil && media == "application/json" && len(r.Header.Values("Content-Type")) == 1
}

func (a api) requireStoreOwner(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	subject, ok := a.subject(w, r)
	if !ok {
		return uuid.Nil, false
	}
	if _, linked := a.linkedPerson(w, r, subject); !linked {
		return uuid.Nil, false
	}
	return subject, true
}

func (a api) ListStoreItems(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	if !validID(id) {
		reject(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	owned, err := a.merchantsQueries.IsStoreOwner(r.Context(), merchantsqueries.IsStoreOwnerParams{
		ProviderSubject: subj,
		StoreID:         id,
	})
	if err != nil {
		reject(w, 503)
		return
	}
	if !owned {
		reject(w, 404)
		return
	}
	rows, err := a.catalogQueries.ListOwnerItems(r.Context(), catalogqueries.ListOwnerItemsParams{
		ProviderSubject: subj,
		StoreID:         id,
	})
	if err != nil {
		reject(w, 503)
		return
	}
	out := make([]httpapi.CatalogItem, 0, len(rows))
	for _, v := range rows {
		out = append(out, catalogItemFromOwner(v.ID, v.StoreID, v.Title, v.Unit, v.PriceMinor, v.Currency, v.StockQty, v.Available, v.Revision))
	}
	respond(w, 200, out)
}

func (a api) CreateStoreItem(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.CreateStoreItemParams) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	if !validID(id) || !validJSONContentType(r) {
		reject(w, 400)
		return
	}
	input, ok := decodeCreateCatalogItem(r.Body)
	if !ok {
		reject(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	itemID, err := a.catalogQueries.CreateCatalogItem(r.Context(), catalogqueries.CreateCatalogItemParams{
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
		reject(w, 503)
	case itemID == 0:
		reject(w, 404)
	case itemID < 0:
		reject(w, 409)
	default:
		row, err := a.catalogQueries.GetOwnerItem(r.Context(), catalogqueries.GetOwnerItemParams{
			ProviderSubject: subj,
			StoreID:         id,
			ID:              itemID,
		})
		if errors.Is(err, pgx.ErrNoRows) {
			reject(w, 404)
			return
		}
		if err != nil {
			reject(w, 503)
			return
		}
		respond(w, 200, catalogItemFromOwner(row.ID, row.StoreID, row.Title, row.Unit, row.PriceMinor, row.Currency, row.StockQty, row.Available, row.Revision))
	}
}

func (a api) UpdateStoreItem(w http.ResponseWriter, r *http.Request, id int64, itemId int64, _ httpapi.UpdateStoreItemParams) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	if !validID(id) || !validID(itemId) || !validJSONContentType(r) {
		reject(w, 400)
		return
	}
	input, revision, ok := decodeUpdateCatalogItem(r.Body)
	if !ok {
		reject(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	next, err := a.catalogQueries.UpdateCatalogItem(r.Context(), catalogqueries.UpdateCatalogItemParams{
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
		reject(w, 503)
	case next == 0:
		reject(w, 404)
	case next < 0:
		reject(w, 409)
	default:
		row, err := a.catalogQueries.GetOwnerItem(r.Context(), catalogqueries.GetOwnerItemParams{
			ProviderSubject: subj,
			StoreID:         id,
			ID:              itemId,
		})
		if errors.Is(err, pgx.ErrNoRows) {
			reject(w, 404)
			return
		}
		if err != nil {
			reject(w, 503)
			return
		}
		respond(w, 200, catalogItemFromOwner(row.ID, row.StoreID, row.Title, row.Unit, row.PriceMinor, row.Currency, row.StockQty, row.Available, row.Revision))
	}
}

func (a api) ListPublicStoreItems(w http.ResponseWriter, r *http.Request, id int64) {
	if !validID(id) {
		reject(w, 400)
		return
	}
	if _, err := a.merchantsQueries.GetPublishedStore(r.Context(), id); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			reject(w, 404)
			return
		}
		reject(w, 503)
		return
	}
	rows, err := a.catalogQueries.ListPublicStoreItems(r.Context(), id)
	if err != nil {
		reject(w, 503)
		return
	}
	out := make([]httpapi.PublicCatalogItem, 0, len(rows))
	for _, v := range rows {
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
	respond(w, 200, out)
}
