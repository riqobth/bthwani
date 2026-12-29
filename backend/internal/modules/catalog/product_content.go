package catalog

import (
	"bytes"
	"encoding/json"
	"net/http"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func parseProductContent(value any, optional bool) ([]byte, bool) {
	if value == nil && optional {
		return []byte(`{"nameEn":"","descriptionAr":"","descriptionEn":""}`), true
	}
	fields, ok := value.(map[string]any)
	if !ok || len(fields) != 3 {
		return nil, false
	}
	for _, key := range []string{"nameEn", "descriptionAr", "descriptionEn"} {
		text, ok := fields[key].(string)
		limit := 2000
		if key == "nameEn" {
			limit = 120
		}
		if !ok || utf8.RuneCountInString(text) > limit || strings.TrimSpace(text) != text ||
			strings.IndexFunc(text, func(r rune) bool {
				return r == utf8.RuneError || unicode.IsControl(r) && !(key != "nameEn" && r == '\n')
			}) >= 0 {
			return nil, false
		}
	}
	raw, err := json.Marshal(fields)
	return raw, err == nil
}

func (a Catalog) UpdateProductContent(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, valid := httpapi.ReadJSONObject(r, 32768)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFieldsWithOptionalNullable(bytes.NewReader(raw), 32768, []string{"storeId", "revision", "content"}, nil, []string{"storeId"})
	revision, revOK := parseCatalogueRevision(f["revision"])
	content, contentOK := parseProductContent(f["content"], false)
	var store pgtype.Int8
	if f["storeId"] != nil {
		id, valid := httpapi.ParseStrictInt64(f["storeId"], 1, 9007199254740991)
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		store = pgtype.Int8{Int64: id, Valid: true}
	}
	if !ok || !revOK || !contentOK {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.UpdateProductContent(r.Context(), queries.UpdateProductContentParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: store, Product: id, Expected: revision, Content: content,
	})
	catalogueResponse(w, data, err)
}
