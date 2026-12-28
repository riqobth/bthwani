package content

import (
	"encoding/base64"
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/content/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/platform/mediaimage"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func iconJSON(w http.ResponseWriter, raw []byte, err error) {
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
	case "409":
		httpapi.WriteError(w, 409)
	default:
		if !json.Valid(raw) {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, json.RawMessage(raw))
	}
}

func (a Content) ListOperatorCategoryIcons(w http.ResponseWriter, r *http.Request) {
	actor, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.ListCategoryIcons(r.Context(), pgtype.UUID{Bytes: actor, Valid: true})
	iconJSON(w, raw, err)
}

func (a Content) UploadOperatorCategoryIcon(w http.ResponseWriter, r *http.Request) {
	actor, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, valid := httpapi.DecodeObjectFields(r.Body, 704000, "base64", "label", "rightsReference", "rightsConfirmed")
	encoded, e := f["base64"].(string)
	label, l := f["label"].(string)
	rights, t := f["rightsReference"].(string)
	confirmed, c := f["rightsConfirmed"].(bool)
	if !valid || !e || !l || !t || !c || !confirmed || label == "" || rights == "" ||
		!httpapi.ValidTextField(label, 80) || !httpapi.ValidTextField(rights, 240) || len(encoded) > 699052 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := base64.StdEncoding.Strict().DecodeString(encoded)
	if err != nil || base64.StdEncoding.EncodeToString(raw) != encoded {
		httpapi.WriteError(w, 400)
		return
	}
	image, valid := mediaimage.SanitizeIcon(raw)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	result, err := a.queries.SaveCategoryIcon(r.Context(), queries.SaveCategoryIconParams{
		Subject: pgtype.UUID{Bytes: actor, Valid: true}, Image: image, Label: label, Rights: rights,
	})
	iconJSON(w, result, err)
}

func validIconDigest(digest string) bool {
	_, ok := httpapi.CategoryIconDigest("image:" + digest)
	return ok
}

func writeIconImage(w http.ResponseWriter, data []byte, digest string, err error) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(data) == 0 || mediaimage.Digest(data) != digest {
		httpapi.WriteError(w, 404)
		return
	}
	w.Header().Set("Content-Type", "image/png")
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	_, _ = w.Write(data)
}

func (a Content) GetOperatorCategoryIconImage(w http.ResponseWriter, r *http.Request, digest string) {
	actor, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !validIconDigest(digest) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.OperatorCategoryIcon(r.Context(), queries.OperatorCategoryIconParams{
		Subject: pgtype.UUID{Bytes: actor, Valid: true}, Version: digest,
	})
	writeIconImage(w, data, digest, err)
}

func (a Content) PublicCategoryIconImage(w http.ResponseWriter, r *http.Request, digest string) {
	if !validIconDigest(digest) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.PublicCategoryIcon(r.Context(), digest)
	writeIconImage(w, data, digest, err)
}
