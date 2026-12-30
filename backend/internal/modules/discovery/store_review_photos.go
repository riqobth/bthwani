package discovery

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validPhotoResult(raw []byte) bool {
	var v httpapi.ReviewPhoto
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
		// Authorize before decoding image data. The write rechecks ownership.
		raw, err := d.queries.ReviewPhoto(r.Context(), p)
		if err != nil || string(raw) == "404" {
			respond(w, raw, err, validPhotoResult)
			return
		}
		if !validPhotoResult(raw) {
			httpapi.WriteError(w, 503)
			return
		}
		input, ok := readReviewPhotoCommand(w, r, mode, false)
		if !ok {
			return
		}
		p.Action, p.Request, p.Expected, p.TextRevision, p.Content, p.Note = input.Action, input.Request, input.Expected, input.TextRevision, input.Content, input.Note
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

func (d Discovery) photoImage(w http.ResponseWriter, r *http.Request, id int64, mode, kind string, revision pgtype.Int8) {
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
	if mode == "operator" {
		raw, err := d.queries.ReviewPhoto(r.Context(), queries.ReviewPhotoParams{Subject: subject, Target: id, Mode: mode, Action: "read"})
		if !checkOperatorPhotoRevision(w, raw, err, revision) {
			return
		}
	}
	data, err := d.queries.ReviewPhotoImage(r.Context(), queries.ReviewPhotoImageParams{Subject: subject, Target: id, Mode: mode, Kind: kind, Expected: revision})
	if mode == "operator" && err == nil && len(data) == 0 {
		httpapi.WriteError(w, 409)
		return
	}
	writeReviewPhotoImage(w, data, err)
}
func (d Discovery) GetCustomerStoreReviewPhotoImage(w http.ResponseWriter, r *http.Request, id int64, kind httpapi.GetCustomerStoreReviewPhotoImageParamsKind) {
	d.photoImage(w, r, id, "customer", string(kind), pgtype.Int8{})
}
func (d Discovery) GetOperatorStoreReviewPhotoImage(w http.ResponseWriter, r *http.Request, id int64, kind httpapi.GetOperatorStoreReviewPhotoImageParamsKind, p httpapi.GetOperatorStoreReviewPhotoImageParams) {
	revision, ok := validPhotoRevision(p.Revision)
	if !ok || revision < 1 {
		httpapi.WriteError(w, 400)
		return
	}
	d.photoImage(w, r, id, "operator", string(kind), pgtype.Int8{Int64: revision, Valid: true})
}
func (d Discovery) GetPublicStoreReviewPhoto(w http.ResponseWriter, r *http.Request, id int64) {
	d.photoImage(w, r, id, "public", "published", pgtype.Int8{})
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
		var v httpapi.ReviewPhotoQueue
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
