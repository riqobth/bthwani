package discovery

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (d Discovery) productPhoto(w http.ResponseWriter, r *http.Request, id, product int64, mode string, write bool) {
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
	if !httpapi.ValidSafeID(id) || mode == "customer" && !httpapi.ValidSafeID(product) {
		httpapi.WriteError(w, 400)
		return
	}
	p := queries.ProductReviewPhotoParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Mode: mode, Action: "read"}
	if mode == "customer" {
		p.Product = pgtype.Int8{Int64: product, Valid: true}
	}
	if write {
		raw, err := d.queries.ProductReviewPhoto(r.Context(), p)
		if err != nil || string(raw) == "404" {
			respond(w, raw, err, validPhotoResult)
			return
		}
		if !validPhotoResult(raw) {
			httpapi.WriteError(w, 503)
			return
		}
		input, ok := readReviewPhotoCommand(w, r, mode, true)
		if !ok {
			return
		}
		p.Action, p.Request, p.Expected, p.TextRevision, p.Content, p.Note, p.Consent = input.Action, input.Request, input.Expected, input.TextRevision, input.Content, input.Note, input.Consent
	}
	raw, err := d.queries.ProductReviewPhoto(r.Context(), p)
	respond(w, raw, err, func(raw []byte) bool {
		if !validPhotoResult(raw) {
			return false
		}
		if mode == "operator" {
			var v httpapi.ReviewPhoto
			return json.Unmarshal(raw, &v) == nil && v.ReviewId == id
		}
		return true
	})
}
func (d Discovery) GetCustomerProductReviewPhoto(w http.ResponseWriter, r *http.Request, id, productId int64) {
	d.productPhoto(w, r, id, productId, "customer", false)
}
func (d Discovery) SetCustomerProductReviewPhoto(w http.ResponseWriter, r *http.Request, id, productId int64) {
	d.productPhoto(w, r, id, productId, "customer", true)
}
func (d Discovery) GetOperatorProductReviewPhoto(w http.ResponseWriter, r *http.Request, id int64) {
	d.productPhoto(w, r, id, 0, "operator", false)
}
func (d Discovery) SetOperatorProductReviewPhoto(w http.ResponseWriter, r *http.Request, id int64) {
	d.productPhoto(w, r, id, 0, "operator", true)
}

func (d Discovery) productPhotoImage(w http.ResponseWriter, r *http.Request, id, product int64, mode, kind string, revision pgtype.Int8) {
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
	if !httpapi.ValidSafeID(id) || mode == "customer" && !httpapi.ValidSafeID(product) || kind != "candidate" && kind != "published" {
		httpapi.WriteError(w, 400)
		return
	}
	p := queries.ProductReviewPhotoImageParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Mode: mode, Kind: kind, Expected: revision}
	if mode == "customer" {
		p.Product = pgtype.Int8{Int64: product, Valid: true}
	}
	if mode == "operator" {
		raw, err := d.queries.ProductReviewPhoto(r.Context(), queries.ProductReviewPhotoParams{Subject: p.Subject, Target: id, Mode: mode, Action: "read"})
		if !checkOperatorPhotoRevision(w, raw, err, revision) {
			return
		}
	}
	data, err := d.queries.ProductReviewPhotoImage(r.Context(), p)
	if mode == "operator" && err == nil && len(data) == 0 {
		httpapi.WriteError(w, 409)
		return
	}
	writeReviewPhotoImage(w, data, err)
}
func (d Discovery) GetCustomerProductReviewPhotoImage(w http.ResponseWriter, r *http.Request, id, productId int64, kind httpapi.GetCustomerProductReviewPhotoImageParamsKind) {
	d.productPhotoImage(w, r, id, productId, "customer", string(kind), pgtype.Int8{})
}
func (d Discovery) GetOperatorProductReviewPhotoImage(w http.ResponseWriter, r *http.Request, id int64, kind httpapi.GetOperatorProductReviewPhotoImageParamsKind, p httpapi.GetOperatorProductReviewPhotoImageParams) {
	revision, ok := validPhotoRevision(p.Revision)
	if !ok || revision < 1 {
		httpapi.WriteError(w, 400)
		return
	}
	d.productPhotoImage(w, r, id, 0, "operator", string(kind), pgtype.Int8{Int64: revision, Valid: true})
}
func (d Discovery) ListOperatorProductReviewPhotos(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorProductReviewPhotosParams) {
	s, ok := d.operator(w, r)
	if !ok {
		return
	}
	before, ok := reviewCursor(r, p.Before)
	if !ok {
		return
	}
	raw, err := d.queries.ProductReviewPhotoQueue(r.Context(), queries.ProductReviewPhotoQueueParams{Subject: pgtype.UUID{Bytes: s, Valid: true}, BeforeID: before})
	respond(w, raw, err, func(raw []byte) bool {
		var v httpapi.ProductReviewPhotoQueue
		if json.Unmarshal(raw, &v) != nil || v.Items == nil || len(v.Items) > 20 || v.More && len(v.Items) != 20 {
			return false
		}
		for i, p := range v.Items {
			if !httpapi.ValidSafeID(p.ReviewId) || !httpapi.ValidSafeID(p.ProductId) || !httpapi.ValidTextField(p.Title, 120) || p.Score < 1 || p.Score > 5 ||
				!validReviewRevision(p.TextRevision) || !validReviewRevision(p.Revision) || i > 0 && v.Items[i-1].ReviewId <= p.ReviewId || before.Valid && p.ReviewId >= before.Int64 {
				return false
			}
		}
		return true
	})
}
func (d Discovery) ListPublicProductReviewPhotos(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListPublicProductReviewPhotosParams) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	before, ok := reviewCursor(r, p.Before)
	if !ok {
		return
	}
	raw, err := d.queries.PublicProductReviewPhotos(r.Context(), queries.PublicProductReviewPhotosParams{Offer: id, BeforeID: before})
	respond(w, raw, err, func(raw []byte) bool {
		var v httpapi.PublicProductReviewPhotoPage
		if json.Unmarshal(raw, &v) != nil || v.Items == nil || len(v.Items) > 20 || v.More && len(v.Items) != 20 {
			return false
		}
		for i, p := range v.Items {
			if !httpapi.ValidSafeID(p.ReviewId) || p.Score < 1 || p.Score > 5 || i > 0 && v.Items[i-1].ReviewId <= p.ReviewId || before.Valid && p.ReviewId >= before.Int64 {
				return false
			}
		}
		return true
	})
}
func (d Discovery) GetPublicProductReviewPhoto(w http.ResponseWriter, r *http.Request, id, photoId int64) {
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(photoId) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := d.queries.PublicProductReviewPhotoImage(r.Context(), queries.PublicProductReviewPhotoImageParams{Offer: id, Target: photoId})
	writeReviewPhotoImage(w, data, err)
}

func (d Discovery) ListOperatorReviewPhotoTakedowns(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorReviewPhotoTakedownsParams) {
	s, ok := d.operator(w, r)
	if !ok {
		return
	}
	before, ok := reviewCursor(r, p.Before)
	if !ok {
		return
	}
	raw, err := d.queries.ReviewPhotoTakedowns(r.Context(), queries.ReviewPhotoTakedownsParams{Subject: pgtype.UUID{Bytes: s, Valid: true}, BeforeID: before})
	respond(w, raw, err, func(raw []byte) bool {
		var v httpapi.ReviewPhotoTakedownQueue
		if json.Unmarshal(raw, &v) != nil || v.Items == nil || len(v.Items) > 20 || v.More && len(v.Items) != 20 {
			return false
		}
		for i, p := range v.Items {
			if !httpapi.ValidSafeID(p.Cursor) || !httpapi.ValidSafeID(p.ReviewId) ||
				(p.Kind != "store" && p.Kind != "product") || !httpapi.ValidTextField(p.Title, 120) ||
				!validReviewRevision(p.TextRevision) || !validReviewRevision(p.Revision) ||
				i > 0 && v.Items[i-1].Cursor <= p.Cursor || before.Valid && p.Cursor >= before.Int64 {
				return false
			}
		}
		return true
	})
}
