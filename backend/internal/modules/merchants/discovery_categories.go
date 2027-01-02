package merchants

import (
	"encoding/json"
	"io"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeDiscoveryCategoryFields(body io.Reader, key string) (map[string]any, bool) {
	return httpapi.DecodeNullableObjectFields(body, 4096, []string{"parentId"},
		key, "nameAr", "destination", "icon", "sortOrder", "active", "parentId")
}

func categoryIDPointer(id pgtype.Int8) *int64 {
	if !id.Valid {
		return nil
	}
	return &id.Int64
}
func categoryResponse(w http.ResponseWriter, raw []byte, err error) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "", "null":
		httpapi.WriteError(w, 403)
	case "400":
		httpapi.WriteError(w, 400)
	case "404":
		httpapi.WriteError(w, 404)
	case "409":
		httpapi.WriteError(w, 409)
	default:
		if !json.Valid(raw) {
			httpapi.WriteError(w, 503)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(200)
		_, _ = w.Write(raw)
	}
}
func (a Merchants) ListDiscoveryCategories(w http.ResponseWriter, r *http.Request) {
	raw, err := a.queries.DiscoveryCategoryPage(r.Context(), queries.DiscoveryCategoryPageParams{})
	categoryResponse(w, raw, err)
}
func (a Merchants) ListOperatorDiscoveryCategories(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.DiscoveryCategoryPage(r.Context(), queries.DiscoveryCategoryPageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, IncludeInactive: true})
	categoryResponse(w, raw, err)
}
func (a Merchants) manageDiscoveryCategory(w http.ResponseWriter, r *http.Request, target int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) || (target != 0 && !httpapi.ValidSafeID(target)) {
		httpapi.WriteError(w, 400)
		return
	}
	key := "requestId"
	if target != 0 {
		key = "revision"
	}
	f, ok := decodeDiscoveryCategoryFields(r.Body, key)
	name, n := f["nameAr"].(string)
	icon, i := f["icon"].(string)
	destination, d := f["destination"].(string)
	active, b := f["active"].(bool)
	_, pos := httpapi.ParseStrictInt64(f["sortOrder"], 0, 10000)
	var request pgtype.UUID
	var expected pgtype.Int8
	var parent any
	if value, exists := f["parentId"]; exists && value != nil {
		id, valid := httpapi.ParseStrictInt64(value, 1, 9007199254740991)
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		parent = id
	}
	if target == 0 {
		text, t := f["requestId"].(string)
		id, validID := httpapi.ParseCanonicalUUID(text)
		if !t || !validID || !active {
			httpapi.WriteError(w, 400)
			return
		}
		request = pgtype.UUID{Bytes: id, Valid: true}
	} else {
		text, t := f["revision"].(string)
		revision, v := sharedStoreCategoryRevision(text)
		if !t || !v {
			httpapi.WriteError(w, 400)
			return
		}
		expected = pgtype.Int8{Int64: revision, Valid: true}
	}
	if !ok || !n || name == "" || !httpapi.ValidTextField(name, 80) || !d || !httpapi.DiscoveryDestination(destination).Valid() || !i || !httpapi.ValidDiscoveryCategoryIcon(icon) || !b || !pos {
		httpapi.WriteError(w, 400)
		return
	}
	payload, err := json.Marshal(map[string]any{"nameAr": name, "destination": destination, "icon": icon, "sortOrder": f["sortOrder"], "active": active, "parentId": parent})
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ManageDiscoveryCategory(r.Context(), queries.ManageDiscoveryCategoryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: target, RequestKey: request, Expected: expected, Payload: payload})
	categoryResponse(w, raw, err)
}
func (a Merchants) CreateOperatorDiscoveryCategory(w http.ResponseWriter, r *http.Request) {
	a.manageDiscoveryCategory(w, r, 0)
}
func (a Merchants) UpdateOperatorDiscoveryCategory(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	a.manageDiscoveryCategory(w, r, id)
}
func (a Merchants) OrderOperatorDiscoveryCategories(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 32768, "order")
	order, array := fields["order"].([]any)
	if !valid || !array || len(order) > 101 {
		httpapi.WriteError(w, 400)
		return
	}
	seen := make(map[int64]bool, len(order))
	for _, entry := range order {
		item, object := entry.(map[string]any)
		id, idOK := httpapi.ParseStrictInt64(item["id"], 1, 9007199254740991)
		text, textOK := item["revision"].(string)
		_, revisionOK := sharedStoreCategoryRevision(text)
		if !object || len(item) != 2 || !idOK || !textOK || !revisionOK || len(text) > 18 || seen[id] {
			httpapi.WriteError(w, 400)
			return
		}
		seen[id] = true
	}
	payload, err := json.Marshal(order)
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OrderDiscoveryCategories(r.Context(), queries.OrderDiscoveryCategoriesParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Ordered: payload,
	})
	categoryResponse(w, raw, err)
}
func (a Merchants) ListOperatorStoreCategoryAssignments(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorStoreCategoryAssignmentsParams) {
	subject, ok := a.requireOperator(w, r)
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
	raw, err := a.queries.StoreCategoryAssignments(r.Context(), queries.StoreCategoryAssignmentsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, AfterID: after})
	categoryResponse(w, raw, err)
}
func (a Merchants) AssignOperatorStoreCategory(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 1024, "categoryId", "revision")
	category, c := httpapi.ParseStrictInt64(f["categoryId"], 1, 9007199254740991)
	text, t := f["revision"].(string)
	revision, v := sharedStoreCategoryRevision(text)
	if !ok || !c || !t || !v {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.AssignStoreCategory(r.Context(), queries.AssignStoreCategoryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Expected: revision, CategoryID: category})
	categoryResponse(w, raw, err)
}

func (a Merchants) ListOperatorStoreReservationCategoryAssignments(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorStoreReservationCategoryAssignmentsParams) {
	subject, ok := a.requireOperator(w, r)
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
	raw, err := a.queries.StoreReservationCategoryAssignments(r.Context(), queries.StoreReservationCategoryAssignmentsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, AfterID: after,
	})
	categoryResponse(w, raw, err)
}

func (a Merchants) AssignOperatorStoreReservationCategory(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, valid := httpapi.DecodeNullableObjectFields(r.Body, 1024, []string{"categoryId"}, "categoryId", "revision")
	category := pgtype.Int8{}
	if f["categoryId"] != nil {
		value, parsed := httpapi.ParseStrictInt64(f["categoryId"], 1, 9007199254740991)
		if !parsed {
			httpapi.WriteError(w, 400)
			return
		}
		category = pgtype.Int8{Int64: value, Valid: true}
	}
	revisionText, isText := f["revision"].(string)
	revision, revisionOK := sharedStoreReservationCategoryRevision(revisionText)
	if !valid || !isText || !revisionOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.AssignStoreReservationCategory(r.Context(), queries.AssignStoreReservationCategoryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id,
		Expected: revision, CategoryID: category,
	})
	categoryResponse(w, raw, err)
}

func sharedStoreCategoryRevision(text string) (int64, bool) {
	n, err := strconv.ParseInt(text, 10, 64)
	return n, err == nil && n > 0 && strconv.FormatInt(n, 10) == text
}

func sharedStoreReservationCategoryRevision(text string) (int64, bool) {
	n, err := strconv.ParseInt(text, 10, 64)
	return n, err == nil && n >= 0 && n <= 9007199254740991 && strconv.FormatInt(n, 10) == text
}
