package content

import (
	"encoding/base64"
	"encoding/json"
	"io"
	"net/http"
	"regexp"
	"strings"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/content/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/platform/mediaimage"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var bannerDigest = regexp.MustCompile(`^[0-9a-f]{64}$`)

func (a Content) GetOperatorBannerImage(w http.ResponseWriter, r *http.Request, id int64) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorBannerImage(r.Context(), id)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var image httpapi.OperatorBannerImage
	if json.Unmarshal(raw, &image) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, image)
}

func (a Content) SetOperatorBannerImage(w http.ResponseWriter, r *http.Request, id int64) {
	actor, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 2800000))
	var fields map[string]json.RawMessage
	if dec.Decode(&fields) != nil || len(fields) != 5 || fields["revision"] == nil || fields["alt"] == nil ||
		fields["rightsReference"] == nil || fields["base64"] == nil || fields["rightsConfirmed"] == nil {
		httpapi.WriteError(w, 400)
		return
	}
	var trailing any
	if dec.Decode(&trailing) != io.EOF {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := json.Marshal(fields)
	var body httpapi.SetOperatorBannerImageInput
	if err != nil || json.Unmarshal(raw, &body) != nil || !httpapi.ValidSafeID(body.Revision) {
		httpapi.WriteError(w, 400)
		return
	}
	alt, rights := strings.TrimSpace(body.Alt), strings.TrimSpace(body.RightsReference)
	var image []byte
	if body.Base64 != "" {
		decoded, err := base64.StdEncoding.Strict().DecodeString(body.Base64)
		if err != nil || base64.StdEncoding.EncodeToString(decoded) != body.Base64 {
			httpapi.WriteError(w, 400)
			return
		}
		image, ok = mediaimage.Sanitize(decoded)
		if !ok || alt == "" || rights == "" || !body.RightsConfirmed {
			httpapi.WriteError(w, 400)
			return
		}
	} else {
		image = []byte{}
		if alt != "" || rights != "" {
			httpapi.WriteError(w, 400)
			return
		}
	}
	result, err := a.queries.SetOperatorBannerImage(r.Context(), queries.SetOperatorBannerImageParams{
		Target: id, Expected: body.Revision, Image: image, Alt: alt, Rights: rights, Actor: pgtype.UUID{Bytes: actor, Valid: true},
	})
	if err != nil {
		switch httpapi.PGCode(err) {
		case "40001":
			httpapi.WriteError(w, 409)
		case "22023", "23514":
			httpapi.WriteError(w, 400)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(result) == 0 || string(result) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var banner httpapi.MerchandisingBanner
	if json.Unmarshal(result, &banner) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, banner)
}

func (a Content) PublicBannerImage(w http.ResponseWriter, r *http.Request, id int64, digest string, params httpapi.PublicBannerImageParams) {
	query := r.URL.Query()
	if !httpapi.ValidSafeID(id) || !bannerDigest.MatchString(digest) || len(query) != 1 || len(query["placement"]) != 1 ||
		query.Get("placement") != string(params.Placement) || !validBannerPlacement(params.Placement) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.PublicBannerImage(r.Context(), queries.PublicBannerImageParams{Target: id, Version: digest, Placement: string(params.Placement)})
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
