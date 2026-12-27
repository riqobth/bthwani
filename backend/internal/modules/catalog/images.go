package catalog

import (
	"encoding/base64"
	"encoding/json"
	"net/http"
	"regexp"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5/pgtype"

	"github.com/riqobth/bthwani/backend/internal/mediaimage"
	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var imageDigest = regexp.MustCompile(`^[0-9a-f]{64}$`)

func imageResponse(w http.ResponseWriter, data []byte) {
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, httpapi.CatalogImage{Digest: mediaimage.Digest(data), Base64: base64.StdEncoding.EncodeToString(data)})
}
func (a Catalog) ListPublicCatalogImages(w http.ResponseWriter, r *http.Request, id int64, params httpapi.ListPublicCatalogImagesParams) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	if len(r.URL.Query()["itemIds"]) > 1 {
		httpapi.WriteError(w, 400)
		return
	}
	var raw []byte
	var err error
	if params.ItemIds == nil {
		raw, err = a.queries.PublicItemImages(r.Context(), id)
	} else {
		parts := strings.Split(*params.ItemIds, ",")
		if len(parts) > 24 {
			httpapi.WriteError(w, 400)
			return
		}
		ids := make([]int64, 0, len(parts))
		seen := make(map[int64]bool, len(parts))
		for _, part := range parts {
			item, parseErr := strconv.ParseInt(part, 10, 64)
			if parseErr != nil || !httpapi.ValidSafeID(item) || strconv.FormatInt(item, 10) != part || seen[item] {
				httpapi.WriteError(w, 400)
				return
			}
			seen[item] = true
			ids = append(ids, item)
		}
		raw, err = a.queries.PublicItemImagesFor(r.Context(), queries.PublicItemImagesForParams{TargetStore: id, Items: ids})
	}
	if err != nil || !json.Valid(raw) {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}
func (a Catalog) GetPublicCatalogImage(w http.ResponseWriter, r *http.Request, id, item int64, digest string) {
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(item) || !imageDigest.MatchString(digest) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.PublicItemImage(r.Context(), queries.PublicItemImageParams{TargetStore: id, TargetItem: item, Version: digest})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(data) == 0 || mediaimage.Digest(data) != digest {
		httpapi.WriteError(w, 404)
		return
	}
	w.Header().Set("Content-Type", "image/jpeg")
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	_, _ = w.Write(data)
}

func (a Catalog) GetOperatorSharedVariantImage(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.OperatorVariantImage(r.Context(), queries.OperatorVariantImageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Variant: id,
	})
	sharedCatalogueResponse(w, data, err)
}

func (a Catalog) SetOperatorSharedVariantImage(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	expected, data, valid := readCatalogImageInput(r)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	status, err := a.queries.SetOperatorVariantImage(r.Context(), queries.SetOperatorVariantImageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Variant: id, Expected: expected, Content: data,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if status != 200 {
		httpapi.WriteError(w, int(status))
		return
	}
	imageResponse(w, data)
}

func readCatalogImageInput(r *http.Request) (string, []byte, bool) {
	fields, valid := httpapi.DecodeStringFields(r.Body, 2796400, "expected", "base64")
	if !valid {
		return "", nil, false
	}
	return decodeCatalogImage(fields["expected"], fields["base64"])
}

func decodeCatalogImage(expected, encoded string) (string, []byte, bool) {
	if (expected != "" && !imageDigest.MatchString(expected)) || len(encoded) > 2796204 {
		return "", nil, false
	}
	data := []byte{}
	if encoded != "" {
		raw, err := base64.StdEncoding.Strict().DecodeString(encoded)
		if err != nil || base64.StdEncoding.EncodeToString(raw) != encoded {
			return "", nil, false
		}
		var valid bool
		data, valid = mediaimage.Sanitize(raw)
		if !valid {
			return "", nil, false
		}
	}
	return expected, data, true
}

func (a Catalog) GetStorePrivateVariantImage(w http.ResponseWriter, r *http.Request, store, variant int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(variant) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.PrivateVariantImage(r.Context(), queries.PrivateVariantImageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: store, Variant: variant,
	})
	sharedCatalogueResponse(w, data, err)
}

func (a Catalog) SetStorePrivateVariantImage(w http.ResponseWriter, r *http.Request, store, variant int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(variant) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 2796800, "expected", "base64", "rightsReference", "rightsConfirmed")
	expected, eok := fields["expected"].(string)
	encoded, bok := fields["base64"].(string)
	rights, rok := fields["rightsReference"].(string)
	confirmed, cok := fields["rightsConfirmed"].(bool)
	if !valid || !eok || !bok || !rok || !cok {
		httpapi.WriteError(w, 400)
		return
	}
	expected, data, valid := decodeCatalogImage(expected, encoded)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	status, err := a.queries.SetPrivateVariantImage(r.Context(), queries.SetPrivateVariantImageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: store, Variant: variant, Expected: expected, Content: data,
		Rights: rights, Confirmed: confirmed,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if status != 200 {
		httpapi.WriteError(w, int(status))
		return
	}
	imageResponse(w, data)
}

func (a Catalog) GetStorePrivateItemImage(w http.ResponseWriter, r *http.Request, store, item int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.PrivateItemImage(r.Context(), queries.PrivateItemImageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: store, Item: item,
	})
	sharedCatalogueResponse(w, data, err)
}

func (a Catalog) SetStorePrivateItemImage(w http.ResponseWriter, r *http.Request, store, item int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 2796800, "expected", "base64", "rightsReference", "rightsConfirmed")
	expected, eok := fields["expected"].(string)
	encoded, bok := fields["base64"].(string)
	rights, rok := fields["rightsReference"].(string)
	confirmed, cok := fields["rightsConfirmed"].(bool)
	if !valid || !eok || !bok || !rok || !cok {
		httpapi.WriteError(w, 400)
		return
	}
	expected, data, valid := decodeCatalogImage(expected, encoded)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	status, err := a.queries.SetPrivateItemImage(r.Context(), queries.SetPrivateItemImageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: store, Item: item, Expected: expected, Content: data,
		Rights: rights, Confirmed: confirmed,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if status != 200 {
		httpapi.WriteError(w, int(status))
		return
	}
	imageResponse(w, data)
}
