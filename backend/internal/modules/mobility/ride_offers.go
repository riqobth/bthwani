package mobility

import (
	"encoding/json"
	"math"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/mobility/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validRideFareOffer(o httpapi.RideFareOffer, id int64) bool {
	return httpapi.ValidSafeID(o.Id) && o.RideId == id && httpapi.ValidSafeID(o.CaptainId) &&
		httpapi.ValidSafeID(o.AmountMinor) && o.CeilingMinor >= o.AmountMinor && httpapi.ValidSafeID(o.CeilingMinor) &&
		httpapi.ValidCurrencyCodeSyntax(o.Currency) && !o.ExpiresAt.IsZero()
}

func writeOfferResult[T any](w http.ResponseWriter, raw []byte, err error, valid func(T) bool) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		switch httpapi.PGCode(err) {
		case "40001", "23505":
			httpapi.WriteError(w, 409)
		case "22023":
			httpapi.WriteError(w, 400)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	switch string(raw) {
	case "", "null", "404":
		httpapi.WriteError(w, 404)
		return
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "403":
		httpapi.WriteError(w, 403)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var result T
	if json.Unmarshal(raw, &result) != nil || !valid(result) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}

func validRideFareOffers(o httpapi.RideFareOffers, id int64) bool {
	if !httpapi.ValidSafeID(o.Revision) || o.Offers == nil || len(o.Offers) > 5 ||
		(o.AutoCeilingMinor != nil && !httpapi.ValidSafeID(*o.AutoCeilingMinor)) {
		return false
	}
	seen := map[int64]bool{}
	for _, offer := range o.Offers {
		if !validRideFareOffer(offer, id) || seen[offer.Id] {
			return false
		}
		seen[offer.Id] = true
	}
	return true
}

func validCustomerRideOffersWithBasis(page httpapi.CustomerRideOffersWithBasis, id int64) bool {
	offers := make([]httpapi.RideFareOffer, 0, len(page.Offers))
	if page.Offers == nil {
		return false
	}
	for _, entry := range page.Offers {
		o := entry.Offer
		if o.CeilingMinor%2 != 0 || entry.Estimate != nil && entry.MinimumFareMinor != nil {
			return false
		}
		if e := entry.Estimate; e != nil {
			distance := float64(e.DistanceKm)
			if !e.IsEstimate || !validVehicleClass(string(e.VehicleClass)) || e.Currency != o.Currency ||
				math.IsNaN(distance) || math.IsInf(distance, 0) || distance < 0 ||
				e.BaseFareMinor < 0 || e.PerKmRateMinor < 0 || e.DistanceFareMinor < 0 ||
				e.MinimumFareMinor < 0 || e.EstimatedTotalMinor != o.CeilingMinor/2 ||
				e.BasisSummary == "" || e.Disclaimer == "" {
				return false
			}
		}
		if entry.MinimumFareMinor != nil && *entry.MinimumFareMinor != o.CeilingMinor/2 {
			return false
		}
		offers = append(offers, o)
	}
	return validRideFareOffers(httpapi.RideFareOffers{
		Revision: page.Revision, AutoCeilingMinor: page.AutoCeilingMinor, Offers: offers,
	}, id)
}

func (a Mobility) ListCustomerRideOffersWithBasis(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ListCustomerRideOffersWithBasis(r.Context(), queries.ListCustomerRideOffersWithBasisParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id,
	})
	writeOfferResult(w, raw, err, func(page httpapi.CustomerRideOffersWithBasis) bool {
		return validCustomerRideOffersWithBasis(page, id)
	})
}

func (a Mobility) ListCustomerRideOffers(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ListCustomerRideOffers(r.Context(), queries.ListCustomerRideOffersParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id})
	writeOfferResult(w, raw, err, func(o httpapi.RideFareOffers) bool { return validRideFareOffers(o, id) })
}

func (a Mobility) SetCustomerRideAutoFare(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeNullableObjectFields(r.Body, 1024, []string{"ceilingMinor"}, "revision", "ceilingMinor")
	revision, valid := httpapi.ParseStrictInt64(fields["revision"], 1, 9007199254740991)
	var ceiling pgtype.Int8
	if fields["ceilingMinor"] != nil {
		n, good := httpapi.ParseStrictInt64(fields["ceilingMinor"], 1, 9007199254740991)
		if !good {
			httpapi.WriteError(w, 400)
			return
		}
		ceiling = pgtype.Int8{Int64: n, Valid: true}
	}
	if !ok || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SetCustomerRideAutoFare(r.Context(), queries.SetCustomerRideAutoFareParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Expected: revision, Ceiling: ceiling})
	writeOfferResult(w, raw, err, func(o httpapi.RideFareOffers) bool { return validRideFareOffers(o, id) })
}

func (a Mobility) SelectCustomerRideOffer(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 1024, "revision", "offerId")
	revision, valid := httpapi.ParseStrictInt64(fields["revision"], 1, 9007199254740991)
	offer, validOffer := httpapi.ParseStrictInt64(fields["offerId"], 1, 9007199254740991)
	if !ok || !valid || !validOffer {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SelectCustomerRideOffer(r.Context(), queries.SelectCustomerRideOfferParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Expected: revision, Offer: offer})
	if err == nil && (string(raw) == "409" || string(raw) == "404" || string(raw) == "400") {
		if string(raw) == "409" {
			httpapi.WriteError(w, 409)
		} else if string(raw) == "404" {
			httpapi.WriteError(w, 404)
		} else {
			httpapi.WriteError(w, 400)
		}
		return
	}
	writeRideResult(w, raw, err, id)
}

func (a Mobility) SubmitCaptainRideOffer(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 2048, []string{"revision", "amountMinor"},
		[]string{"vehicleId", "selectionRevision", "identityRevision"})
	revision, valid := httpapi.ParseStrictInt64(fields["revision"], 1, 9007199254740991)
	amount, validAmount := httpapi.ParseStrictInt64(fields["amountMinor"], 1, 9007199254740991)
	var binding [3]pgtype.Int8
	for i, key := range []string{"vehicleId", "selectionRevision", "identityRevision"} {
		if value, exists := fields[key]; exists {
			n, good := httpapi.ParseStrictInt64(value, 1, 9007199254740991)
			if !good {
				httpapi.WriteError(w, 400)
				return
			}
			binding[i] = pgtype.Int8{Int64: n, Valid: true}
		}
	}
	if !ok || !valid || !validAmount || binding[0].Valid != binding[1].Valid || binding[1].Valid != binding[2].Valid {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SubmitCaptainRideOffer(r.Context(), queries.SubmitCaptainRideOfferParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Expected: revision, Amount: amount,
		Vehicle: binding[0], Selection: binding[1], IdentityRev: binding[2]})
	writeOfferResult(w, raw, err, func(o httpapi.RideFareOffer) bool { return validRideFareOffer(o, id) && o.AmountMinor == amount })
}
