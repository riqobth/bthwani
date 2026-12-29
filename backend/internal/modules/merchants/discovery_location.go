package merchants

import (
	"bytes"
	"encoding/json"
	"errors"
	"math"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func discoveryPoint(lat, lon pgtype.Float8) (*httpapi.StoreDiscoveryPoint, bool) {
	if !lat.Valid && !lon.Valid {
		return nil, true
	}
	if !lat.Valid || !lon.Valid || math.IsNaN(lat.Float64) || math.IsNaN(lon.Float64) ||
		math.IsInf(lat.Float64, 0) || math.IsInf(lon.Float64, 0) || math.Abs(lat.Float64) > 90 || math.Abs(lon.Float64) > 180 {
		return nil, false
	}
	return &httpapi.StoreDiscoveryPoint{Latitude: lat.Float64, Longitude: lon.Float64}, true
}

func decodeDiscoveryLocation(r *http.Request) (int64, int64, pgtype.Float8, pgtype.Float8, bool) {
	fields, ok := httpapi.DecodeNullableObjectFields(r.Body, 1024, []string{"latitude", "longitude"},
		"profileRevision", "revision", "latitude", "longitude")
	if !ok {
		return 0, 0, pgtype.Float8{}, pgtype.Float8{}, false
	}
	rev, okR := fields["revision"].(string)
	profile, okP := fields["profileRevision"].(string)
	expected, errR := strconv.ParseInt(rev, 10, 64)
	version, errP := strconv.ParseInt(profile, 10, 64)
	if !okR || !okP || errR != nil || errP != nil || expected < 0 || version < 1 ||
		strconv.FormatInt(expected, 10) != rev || strconv.FormatInt(version, 10) != profile {
		return 0, 0, pgtype.Float8{}, pgtype.Float8{}, false
	}
	var lat, lon pgtype.Float8
	if fields["latitude"] != nil || fields["longitude"] != nil {
		a, okA := fields["latitude"].(json.Number)
		b, okB := fields["longitude"].(json.Number)
		x, errA := a.Float64()
		y, errB := b.Float64()
		if !okA || !okB || errA != nil || errB != nil {
			return 0, 0, lat, lon, false
		}
		lat = pgtype.Float8{Float64: x, Valid: true}
		lon = pgtype.Float8{Float64: y, Valid: true}
	}
	_, valid := discoveryPoint(lat, lon)
	return expected, version, lat, lon, valid
}

func (a Merchants) GetStoreDiscoveryLocation(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	if _, ok = a.requireLinkedPersonID(w, r, subject); !ok {
		return
	}
	row, err := a.queries.GetStoreDiscoveryLocation(r.Context(), queries.GetStoreDiscoveryLocationParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id,
	})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	point, valid := discoveryPoint(row.Latitude, row.Longitude)
	if !valid || row.ProfileRevision < 1 || row.Revision < 0 {
		httpapi.WriteError(w, 503)
		return
	}
	result := httpapi.StoreDiscoveryLocation{City: row.City, Address: row.Address,
		ProfileRevision: strconv.FormatInt(row.ProfileRevision, 10), Revision: strconv.FormatInt(row.Revision, 10)}
	if point != nil {
		result.Latitude = &point.Latitude
		result.Longitude = &point.Longitude
	}
	pending, pendingValid := discoveryPoint(row.PendingLatitude, row.PendingLongitude)
	if !pendingValid {
		httpapi.WriteError(w, 503)
		return
	}
	if pending != nil {
		result.PendingLatitude = &pending.Latitude
		result.PendingLongitude = &pending.Longitude
	}
	httpapi.WriteJSON(w, 200, result)
}

func (a Merchants) SaveStoreDiscoveryLocation(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.SaveStoreDiscoveryLocationParams) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	revision, profile, lat, lon, ok := decodeDiscoveryLocation(r)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	if _, ok = a.requireLinkedPersonID(w, r, subject); !ok {
		return
	}
	next, err := a.queries.SetStoreDiscoveryLocation(r.Context(), queries.SetStoreDiscoveryLocationParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Expected: revision, Profile: profile, Latitude: lat, Longitude: lon,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == -2:
		httpapi.WriteError(w, 404)
	case next == -1:
		httpapi.WriteError(w, 409)
	case next < 0:
		httpapi.WriteError(w, 400)
	default:
		a.GetStoreDiscoveryLocation(w, r, id)
	}
}

func (a Merchants) GetOperatorStoreDiscoveryLocation(w http.ResponseWriter, r *http.Request, id int64, params httpapi.GetOperatorStoreDiscoveryLocationParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var before pgtype.Int8
	if params.BeforeReviewRevision != nil {
		revision, valid := preparationRevision(*params.BeforeReviewRevision)
		if !valid || revision < 1 {
			httpapi.WriteError(w, 400)
			return
		}
		before = pgtype.Int8{Int64: revision, Valid: true}
	}
	row, err := a.queries.GetOperatorStoreDiscoveryLocation(r.Context(), id)
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	point, valid := discoveryPoint(row.Latitude, row.Longitude)
	pending, pendingValid := discoveryPoint(row.PendingLatitude, row.PendingLongitude)
	if !valid || !pendingValid || row.ProfileRevision < 1 || row.Revision < 0 {
		httpapi.WriteError(w, 503)
		return
	}
	result := httpapi.StoreDiscoveryLocation{
		City: row.City, Address: row.Address,
		ProfileRevision: strconv.FormatInt(row.ProfileRevision, 10),
		Revision:        strconv.FormatInt(row.Revision, 10),
	}
	if point != nil {
		result.Latitude = &point.Latitude
		result.Longitude = &point.Longitude
	}
	if pending != nil {
		result.PendingLatitude = &pending.Latitude
		result.PendingLongitude = &pending.Longitude
	}
	raw, err := a.queries.OperatorStoreLocationReviews(r.Context(), queries.OperatorStoreLocationReviewsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Before: before,
	})
	var reviews []httpapi.StoreDiscoveryLocationReview
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	if err != nil || decoder.Decode(&reviews) != nil || reviews == nil || len(reviews) > 100 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, review := range reviews {
		before, bOK := preparationRevision(review.BeforeRevision)
		after, aOK := preparationRevision(review.AfterRevision)
		profile, pOK := preparationRevision(review.ProfileRevision)
		if review.StoreId != id || review.ActorId < 1 || !bOK || !aOK || !pOK || before < 1 ||
			after != before+1 || profile < 1 || review.ReviewedAt.IsZero() || !validSuspensionReason(review.Reason) ||
			(review.Decision != "approved" && review.Decision != "rejected") {
			httpapi.WriteError(w, 503)
			return
		}
	}
	result.Reviews = &reviews
	httpapi.WriteJSON(w, 200, result)
}

func (a Merchants) ReviewOperatorStoreDiscoveryLocation(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "revision", "approve", "reason")
	revStr, okR := fields["revision"].(string)
	approve, okA := fields["approve"].(bool)
	reason, okReason := fields["reason"].(string)
	rev, err := strconv.ParseInt(revStr, 10, 64)
	if !ok || !okR || !okA || !okReason || !validSuspensionReason(reason) || err != nil || rev < 1 || strconv.FormatInt(rev, 10) != revStr {
		httpapi.WriteError(w, 400)
		return
	}
	next, err := a.queries.ReviewStoreDiscoveryLocation(r.Context(), queries.ReviewStoreDiscoveryLocationParams{
		OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Expected: rev, Approve: approve, Reason: reason,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == -2:
		httpapi.WriteError(w, 404)
	case next == -1:
		httpapi.WriteError(w, 409)
	case next < 0:
		httpapi.WriteError(w, 400)
	default:
		a.GetOperatorStoreDiscoveryLocation(w, r, id, httpapi.GetOperatorStoreDiscoveryLocationParams{})
	}
}
