package catalog

import (
	"bytes"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"image"
	"image/color"
	"image/draw"
	"image/jpeg"
	_ "image/png"
	"net/http"
	"regexp"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const maxCatalogImage = 2 * 1024 * 1024

var imageDigest = regexp.MustCompile(`^[0-9a-f]{64}$`)

func digestImage(data []byte) string {
	if len(data) == 0 {
		return ""
	}
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:])
}

// Decode within bounded dimensions and re-encode to remove metadata and
// embedded content. Transparent pixels are composited onto white.
func sanitizeCatalogImage(data []byte) ([]byte, bool) {
	if len(data) < 16 || len(data) > maxCatalogImage {
		return nil, false
	}
	cfg, format, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil || (format != "jpeg" && format != "png") || cfg.Width < 1 || cfg.Height < 1 ||
		cfg.Width > 2048 || cfg.Height > 2048 || cfg.Width*cfg.Height > 4_000_000 {
		return nil, false
	}
	src, _, err := image.Decode(bytes.NewReader(data))
	if err != nil {
		return nil, false
	}
	dst := image.NewRGBA(image.Rect(0, 0, cfg.Width, cfg.Height))
	draw.Draw(dst, dst.Bounds(), &image.Uniform{C: color.White}, image.Point{}, draw.Src)
	draw.Draw(dst, dst.Bounds(), src, src.Bounds().Min, draw.Over)
	var out bytes.Buffer
	if jpeg.Encode(&out, dst, &jpeg.Options{Quality: 80}) != nil || out.Len() > maxCatalogImage {
		return nil, false
	}
	return out.Bytes(), true
}
func imageResponse(w http.ResponseWriter, data []byte) {
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, httpapi.CatalogImage{Digest: digestImage(data), Base64: base64.StdEncoding.EncodeToString(data)})
}
func (a Catalog) GetOwnerCatalogImage(w http.ResponseWriter, r *http.Request, id, item int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(item) {
		httpapi.WriteError(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	_, err := a.queries.GetOwnerItem(r.Context(), queries.GetOwnerItemParams{ProviderSubject: subj, StoreID: id, ID: item})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	data, err := a.queries.OwnerImage(r.Context(), queries.OwnerImageParams{Subject: subj, TargetStore: id, TargetItem: item})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	imageResponse(w, data)
}
func (a Catalog) SetOwnerCatalogImage(w http.ResponseWriter, r *http.Request, id, item int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(item) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	_, ownerErr := a.queries.GetOwnerItem(r.Context(), queries.GetOwnerItemParams{ProviderSubject: subj, StoreID: id, ID: item})
	if errors.Is(ownerErr, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if ownerErr != nil {
		httpapi.WriteError(w, 503)
		return
	}
	fields, valid := httpapi.DecodeStringFields(r.Body, 2796400, "expected", "base64")
	expected, encoded := fields["expected"], fields["base64"]
	if !valid || (expected != "" && !imageDigest.MatchString(expected)) || len(encoded) > 2796204 {
		httpapi.WriteError(w, 400)
		return
	}
	var data []byte
	if encoded != "" {
		raw, err := base64.StdEncoding.Strict().DecodeString(encoded)
		if err != nil || base64.StdEncoding.EncodeToString(raw) != encoded {
			httpapi.WriteError(w, 400)
			return
		}
		var ok bool
		data, ok = sanitizeCatalogImage(raw)
		if !ok {
			httpapi.WriteError(w, 400)
			return
		}
	}
	// A non-nil empty byte slice represents removal rather than SQL NULL.
	if data == nil {
		data = []byte{}
	}
	status, err := a.queries.SetOwnerImage(r.Context(), queries.SetOwnerImageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, TargetItem: item, Expected: expected, Content: data,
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
	if len(data) == 0 || digestImage(data) != digest {
		httpapi.WriteError(w, 404)
		return
	}
	w.Header().Set("Content-Type", "image/jpeg")
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	_, _ = w.Write(data)
}
