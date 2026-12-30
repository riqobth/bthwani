package discovery

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/platform/mediaimage"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validPhotoRevision(s string) (int64, bool) {
	n, err := strconv.ParseInt(s, 10, 64)
	return n, err == nil && n >= 0 && n < 9223372036854775807 && strconv.FormatInt(n, 10) == s
}
func validPhotoResult(raw []byte) bool {
	var v httpapi.StoreReviewPhoto
	return json.Unmarshal(raw, &v) == nil && httpapi.ValidSafeID(v.ReviewId) &&
		func() bool { _, ok := validPhotoRevision(v.Revision); return ok }() && validReviewRevision(v.TextRevision) &&
		(!v.CanApprove || v.Candidate)
}
func (d Discovery) photo(w http.ResponseWriter, r *http.Request, id int64, mode string, write bool) {
	var subject [16]byte
	if mode == "operator" {
		s, ok := d.operator(w, r)
		if !ok {
			return
		}
		subject = s
	} else {
		s, ok := d.subject(w, r)
		if !ok {
			return
		}
		subject = s
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	p := queries.ReviewPhotoParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Mode: mode, Action: "read"}
	if write {
		if !httpapi.ValidJSONContentType(r) {
			httpapi.WriteError(w, 400)
			return
		}
		// Check current ownership before decoding the image. The write checks it again.
		raw, err := d.queries.ReviewPhoto(r.Context(), p)
		if err != nil || string(raw) == "404" {
			respond(w, raw, err, validPhotoResult)
			return
		}
		if !validPhotoResult(raw) {
			httpapi.WriteError(w, 503)
			return
		}
		f, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 2800000, []string{"action", "requestId", "revision", "textRevision"}, []string{"base64", "note"})
		action, aok := f["action"].(string)
		key, kok := httpapi.ParseCanonicalUUID(f["requestId"])
		rev, rok := f["revision"].(string)
		tr, tok := f["textRevision"].(string)
		expected, valid := validPhotoRevision(rev)
		textRev, textValid := reviewRevision(tr)
		if !ok || !aok || !kok || !rok || !tok || !valid || !textValid ||
			(mode == "customer" && action != "upload" && action != "discard" && action != "remove") ||
			(mode == "operator" && action != "approve" && action != "reject") {
			httpapi.WriteError(w, 400)
			return
		}
		p.Action = action
		p.Request = pgtype.UUID{Bytes: key, Valid: true}
		p.Expected = pgtype.Int8{Int64: expected, Valid: true}
		p.TextRevision = pgtype.Int8{Int64: textRev, Valid: true}
		encoded, hasImage := f["base64"]
		note, hasNote := f["note"]
		if action == "upload" {
			s, ok := encoded.(string)
			if !hasImage || !ok || len(s) > 2796204 {
				httpapi.WriteError(w, 400)
				return
			}
			data, err := base64.StdEncoding.Strict().DecodeString(s)
			if err != nil || base64.StdEncoding.EncodeToString(data) != s {
				httpapi.WriteError(w, 400)
				return
			}
			clean, ok := mediaimage.Sanitize(data)
			if !ok || len(clean) > mediaimage.MaxBytes {
				httpapi.WriteError(w, 400)
				return
			}
			p.Content = clean
		} else if hasImage {
			httpapi.WriteError(w, 400)
			return
		}
		if mode == "operator" {
			s, ok := note.(string)
			if !hasNote || !ok || !httpapi.ValidTextField(s, 500) {
				httpapi.WriteError(w, 400)
				return
			}
			p.Note = pgtype.Text{String: s, Valid: true}
		} else if hasNote {
			httpapi.WriteError(w, 400)
			return
		}
	}
	raw, err := d.queries.ReviewPhoto(r.Context(), p)
	respond(w, raw, err, validPhotoResult)
}
func (d Discovery) GetCustomerStoreReviewPhoto(w http.ResponseWriter, r *http.Request, id int64) {
	d.photo(w, r, id, "customer", false)
}
func (d Discovery) SetCustomerStoreReviewPhoto(w http.ResponseWriter, r *http.Request, id int64) {
	d.photo(w, r, id, "customer", true)
}
func (d Discovery) GetOperatorStoreReviewPhoto(w http.ResponseWriter, r *http.Request, id int64) {
	d.photo(w, r, id, "operator", false)
}
func (d Discovery) SetOperatorStoreReviewPhoto(w http.ResponseWriter, r *http.Request, id int64) {
	d.photo(w, r, id, "operator", true)
}

func (d Discovery) photoImage(w http.ResponseWriter, r *http.Request, id int64, mode, kind string) {
	w.Header().Set("X-Content-Type-Options", "nosniff")
	var subject pgtype.UUID
	if mode != "public" {
		var s [16]byte
		var ok bool
		if mode == "operator" {
			s, ok = d.operator(w, r)
		} else {
			s, ok = d.subject(w, r)
		}
		if !ok {
			return
		}
		subject = pgtype.UUID{Bytes: s, Valid: true}
	}
	if !httpapi.ValidSafeID(id) || (kind != "candidate" && kind != "published") {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := d.queries.ReviewPhotoImage(r.Context(), queries.ReviewPhotoImageParams{Subject: subject, Target: id, Mode: mode, Kind: kind})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(data) == 0 {
		httpapi.WriteError(w, 404)
		return
	}
	if len(data) < 3 || !bytes.Equal(data[:3], []byte{0xff, 0xd8, 0xff}) {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	httpapi.WriteJSON(w, 200, httpapi.CatalogImage{Digest: mediaimage.Digest(data), Base64: base64.StdEncoding.EncodeToString(data)})
}
func (d Discovery) GetCustomerStoreReviewPhotoImage(w http.ResponseWriter, r *http.Request, id int64, kind httpapi.GetCustomerStoreReviewPhotoImageParamsKind) {
	d.photoImage(w, r, id, "customer", string(kind))
}
func (d Discovery) GetOperatorStoreReviewPhotoImage(w http.ResponseWriter, r *http.Request, id int64, kind httpapi.GetOperatorStoreReviewPhotoImageParamsKind) {
	d.photoImage(w, r, id, "operator", string(kind))
}
func (d Discovery) GetPublicStoreReviewPhoto(w http.ResponseWriter, r *http.Request, id int64) {
	d.photoImage(w, r, id, "public", "published")
}
func (d Discovery) ListOperatorStoreReviewPhotos(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorStoreReviewPhotosParams) {
	s, ok := d.operator(w, r)
	if !ok {
		return
	}
	before, ok := reviewCursor(r, p.Before)
	if !ok {
		return
	}
	raw, err := d.queries.ReviewPhotoQueue(r.Context(), queries.ReviewPhotoQueueParams{Subject: pgtype.UUID{Bytes: s, Valid: true}, BeforeID: before})
	respond(w, raw, err, func(raw []byte) bool {
		var v httpapi.StoreReviewPhotoQueue
		if json.Unmarshal(raw, &v) != nil || v.Items == nil || len(v.Items) > 20 || v.More && len(v.Items) != 20 {
			return false
		}
		for i, p := range v.Items {
			if !httpapi.ValidSafeID(p.ReviewId) || !httpapi.ValidSafeID(p.StoreId) || !httpapi.ValidTextField(p.Body, 500) ||
				!validReviewRevision(p.TextRevision) || !validReviewRevision(p.Revision) ||
				i > 0 && v.Items[i-1].ReviewId <= p.ReviewId || before.Valid && p.ReviewId >= before.Int64 {
				return false
			}
		}
		return true
	})
}
