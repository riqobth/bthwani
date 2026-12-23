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

func categoryPayload(fields map[string]any) ([]byte, bool) {
	ar, a := fields["nameAr"].(string)
	en, e := fields["nameEn"].(string)
	active, b := fields["active"].(bool)
	aliases, l := fields["aliases"].([]any)
	if !a || !e || !b || !l || ar == "" || !httpapi.ValidTextField(ar, 120) || !httpapi.ValidTextField(en, 120) || len(aliases) > 8 {
		return nil, false
	}
	for _, v := range aliases {
		s, ok := v.(string)
		if !ok || len([]rune(s)) < 3 || !httpapi.ValidTextField(s, 80) {
			return nil, false
		}
	}
	raw, err := json.Marshal(map[string]any{"nameAr": ar, "nameEn": en, "active": active, "aliases": aliases})
	return raw, err == nil
}

func (a Catalog) ListOperatorProductCategories(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorProductCategoriesParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	after := int64(0)
	if p.After != nil {
		after = *p.After
	}
	if after < 0 || after > 9007199254740991 {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.ProductCategoryPage(r.Context(), queries.ProductCategoryPageParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, AfterID: after})
	sharedCatalogueResponse(w, data, err)
}

func (a Catalog) CreateOperatorProductCategory(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 8192, "requestId", "nameAr", "nameEn", "aliases", "active")
	key, k := f["requestId"].(string)
	id, err := uuid.Parse(key)
	raw, valid := categoryPayload(f)
	if !ok || !k || err != nil || id == uuid.Nil || id.String() != key || !valid || f["active"] != true {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.ManageProductCategory(r.Context(), queries.ManageProductCategoryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Action: "create", RequestKey: pgtype.UUID{Bytes: id, Valid: true}, Payload: raw,
	})
	sharedCatalogueResponse(w, data, err)
}

func (a Catalog) UpdateOperatorProductCategory(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 8192, "revision", "nameAr", "nameEn", "aliases", "active")
	rev, v := sharedRevision(f["revision"])
	raw, valid := categoryPayload(f)
	if !ok || !v || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.ManageProductCategory(r.Context(), queries.ManageProductCategoryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Action: "update", Target: id, Expected: pgtype.Int8{Int64: rev, Valid: true}, Payload: raw,
	})
	sharedCatalogueResponse(w, data, err)
}

func (a Catalog) AssignOperatorProductCategory(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeNullableObjectFields(r.Body, 4096, []string{"categoryId"}, "revision", "categoryId")
	rev, v := sharedRevision(f["revision"])
	var category pgtype.Int8
	if f["categoryId"] != nil {
		number, good := f["categoryId"].(json.Number)
		n, err := strconv.ParseInt(string(number), 10, 64)
		if !good || err != nil || strconv.FormatInt(n, 10) != string(number) || !httpapi.ValidSafeID(n) {
			httpapi.WriteError(w, 400)
			return
		}
		category = pgtype.Int8{Int64: n, Valid: true}
	}
	if !ok || !v {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.AssignProductCategory(r.Context(), queries.AssignProductCategoryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Product: id, Expected: rev, Category: category,
	})
	sharedCatalogueResponse(w, data, err)
}

func (a Catalog) SuggestStoreProductCategories(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 32768, "titles")
	titles, v := f["titles"].([]any)
	if !ok || !v || len(titles) < 1 || len(titles) > 100 {
		httpapi.WriteError(w, 400)
		return
	}
	for _, t := range titles {
		s, good := t.(string)
		if !good || s == "" || strings.TrimSpace(s) != s || !httpapi.ValidTextField(s, 120) {
			httpapi.WriteError(w, 400)
			return
		}
	}
	raw, err := json.Marshal(titles)
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.SuggestProductCategories(r.Context(), queries.SuggestProductCategoriesParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, Titles: raw,
	})
	sharedCatalogueResponse(w, data, err)
}
