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

func checkOperatorPhotoRevision(w http.ResponseWriter, raw []byte, err error, expected pgtype.Int8) bool {
	if err != nil || string(raw) == "404" {
		respond(w, raw, err, validPhotoResult)
		return false
	}
	var photo httpapi.ReviewPhoto
	if json.Unmarshal(raw, &photo) != nil || !validPhotoResult(raw) {
		httpapi.WriteError(w, 503)
		return false
	}
	revision, ok := validPhotoRevision(photo.Revision)
	if !ok || !expected.Valid || revision != expected.Int64 {
		httpapi.WriteError(w, 409)
		return false
	}
	return true
}

func validPhotoRevision(s string) (int64, bool) {
	n, err := strconv.ParseInt(s, 10, 64)
	return n, err == nil && n >= 0 && n < 9223372036854775807 && strconv.FormatInt(n, 10) == s
}

func readReviewPhotoCommand(w http.ResponseWriter, r *http.Request, mode string, requireConsent bool) (queries.ProductReviewPhotoParams, bool) {
	var p queries.ProductReviewPhotoParams
	invalid := func() (queries.ProductReviewPhotoParams, bool) { httpapi.WriteError(w, 400); return p, false }
	if !httpapi.ValidJSONContentType(r) {
		return invalid()
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 2800000, []string{"action", "requestId", "revision", "textRevision"}, []string{"base64", "note", "consent"})
	action, aok := fields["action"].(string)
	key, kok := httpapi.ParseCanonicalUUID(fields["requestId"])
	rev, rok := fields["revision"].(string)
	tr, tok := fields["textRevision"].(string)
	expected, valid := validPhotoRevision(rev)
	textRev, textValid := reviewRevision(tr)
	if !ok || !aok || !kok || !rok || !tok || !valid || !textValid ||
		(mode == "customer" && action != "upload" && action != "discard" && action != "remove") ||
		(mode == "operator" && action != "approve" && action != "reject" && action != "remove") {
		return invalid()
	}
	p.Action = action
	p.Request = pgtype.UUID{Bytes: key, Valid: true}
	p.Expected = pgtype.Int8{Int64: expected, Valid: true}
	p.TextRevision = pgtype.Int8{Int64: textRev, Valid: true}
	encoded, hasImage := fields["base64"]
	note, hasNote := fields["note"]
	consent, hasConsent := fields["consent"]
	if requireConsent && action == "upload" {
		v, ok := consent.(bool)
		if !hasConsent || !ok || !v {
			return invalid()
		}
		p.Consent = pgtype.Bool{Bool: true, Valid: true}
	} else if hasConsent {
		return invalid()
	}
	if mode == "operator" {
		s, ok := note.(string)
		if !hasNote || !ok || !httpapi.ValidTextField(s, 500) {
			return invalid()
		}
		p.Note = pgtype.Text{String: s, Valid: true}
	} else if hasNote {
		return invalid()
	}
	if action == "upload" {
		s, ok := encoded.(string)
		if !hasImage || !ok || len(s) > 2796204 {
			return invalid()
		}
		data, err := base64.StdEncoding.Strict().DecodeString(s)
		if err != nil || base64.StdEncoding.EncodeToString(data) != s {
			return invalid()
		}
		clean, ok := mediaimage.Sanitize(data)
		if !ok || len(clean) > mediaimage.MaxBytes {
			return invalid()
		}
		p.Content = clean
	} else if hasImage {
		return invalid()
	}
	return p, true
}

func writeReviewPhotoImage(w http.ResponseWriter, data []byte, err error) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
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
	httpapi.WriteJSON(w, 200, httpapi.CatalogImage{Digest: mediaimage.Digest(data), Base64: base64.StdEncoding.EncodeToString(data)})
}
