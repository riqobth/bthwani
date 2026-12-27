package commerce

import (
	"bytes"
	"encoding/json"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Commerce) SaveCheckoutAttempt(w http.ResponseWriter, r *http.Request) {
	a.saveCheckoutAttempt(w, r, nil)
}

func (a Commerce) SaveCheckoutJourneyStore(w http.ResponseWriter, r *http.Request, params httpapi.SaveCheckoutJourneyStoreParams) {
	a.saveCheckoutAttempt(w, r, &params.JourneyId)
}

func (a Commerce) saveCheckoutAttempt(w http.ResponseWriter, r *http.Request, journeyID *uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if journeyID != nil && *journeyID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	input, _, _, ok := decodeReviewedCheckout(r)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	reviewed, err := checkoutBody(input)
	if err != nil || len(reviewed) > 65536 {
		httpapi.WriteError(w, 400)
		return
	}
	owner := pgtype.UUID{Bytes: subject, Valid: true}
	requestKey := pgtype.UUID{Bytes: input.RequestId, Valid: true}
	var result int64
	if journeyID == nil {
		result, err = a.queries.SaveCheckoutAttempt(r.Context(), commercequeries.SaveCheckoutAttemptParams{Subject: owner, RequestKey: requestKey, Reviewed: reviewed})
	} else {
		result, err = a.queries.SaveCheckoutJourneyStore(r.Context(), commercequeries.SaveCheckoutJourneyStoreParams{Subject: owner,
			JourneyKey: pgtype.UUID{Bytes: *journeyID, Valid: true}, RequestKey: requestKey, Reviewed: reviewed})
	}
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case result == -4:
		httpapi.WriteError(w, 403)
	case result != 1:
		httpapi.WriteError(w, 409)
	default:
		httpapi.WriteJSON(w, 200, input)
	}
}

func (a Commerce) GetCheckoutAttempt(w http.ResponseWriter, r *http.Request, params httpapi.GetCheckoutAttemptParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.ActiveCheckoutAttempt(r.Context(), commercequeries.ActiveCheckoutAttemptParams{
		Subject:         pgtype.UUID{Bytes: subject, Valid: true},
		IncludeHandover: true,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if bytes.Equal(raw, []byte("null")) {
		httpapi.WriteError(w, 404)
		return
	}
	if !allowPinnedCheckout(w, r, raw) {
		return
	}
	if params.IncludeHandover == nil || !*params.IncludeHandover {
		var reviewed map[string]any
		if json.Unmarshal(raw, &reviewed) != nil || hasMixedCheckout(reviewed) || hasCampaignSource(reviewed) {
			httpapi.WriteError(w, 409)
			return
		}
		// Match the legacy projection after checking whether the full intent can
		// safely be represented by this client.
		var projected map[string]json.RawMessage
		if json.Unmarshal(raw, &projected) != nil || projected == nil {
			httpapi.WriteError(w, 503)
			return
		}
		for _, key := range []string{"handoverMethod", "deliveryDestination", "deliverySource", "pickupSelection", "savedAddressId"} {
			delete(projected, key)
		}
		raw, err = json.Marshal(projected)
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
	}
	input, _, _, ok := decodeCreateOrder(bytes.NewReader(raw))
	if !ok || !validReviewedCheckout(input) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, input)
}

func (a Commerce) ListCheckoutAttempts(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.ListCheckoutAttempts(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	var reviews []json.RawMessage
	if err != nil || json.Unmarshal(raw, &reviews) != nil || reviews == nil || len(reviews) > 20 {
		httpapi.WriteError(w, 503)
		return
	}
	if !allowPinnedCheckout(w, r, raw) {
		return
	}
	result := make([]httpapi.CreateOrderInput, 0, len(reviews))
	for _, review := range reviews {
		input, _, _, ok := decodeCreateOrder(bytes.NewReader(review))
		if !ok || !validReviewedCheckout(input) {
			httpapi.WriteError(w, 503)
			return
		}
		result = append(result, input)
	}
	httpapi.WriteJSON(w, 200, result)
}

func (a Commerce) GetCheckoutJourney(w http.ResponseWriter, r *http.Request, params httpapi.GetCheckoutJourneyParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var key pgtype.UUID
	if params.JourneyId != nil {
		if *params.JourneyId == uuid.Nil {
			httpapi.WriteError(w, 400)
			return
		}
		key = pgtype.UUID{Bytes: *params.JourneyId, Valid: true}
	}
	raw, err := a.queries.ReadCheckoutJourney(r.Context(), commercequeries.ReadCheckoutJourneyParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, JourneyKey: key})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if bytes.Equal(raw, []byte("null")) {
		httpapi.WriteError(w, 404)
		return
	}
	if !allowPinnedCheckout(w, r, raw) {
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func (a Commerce) ListCheckoutJourneys(w http.ResponseWriter, r *http.Request, params httpapi.ListCheckoutJourneysParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	limit := 10
	if params.Limit != nil {
		limit = *params.Limit
	}
	if limit < 1 || limit > 20 {
		httpapi.WriteError(w, 400)
		return
	}
	var before pgtype.UUID
	if params.BeforeJourneyId != nil {
		if *params.BeforeJourneyId == uuid.Nil {
			httpapi.WriteError(w, 400)
			return
		}
		before = pgtype.UUID{Bytes: *params.BeforeJourneyId, Valid: true}
	}
	raw, err := a.queries.ListCheckoutJourneys(r.Context(), commercequeries.ListCheckoutJourneysParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestedLimit: int32(limit), BeforeJourney: before,
	})
	var journeys []json.RawMessage
	if err != nil || json.Unmarshal(raw, &journeys) != nil || journeys == nil || len(journeys) > limit {
		httpapi.WriteError(w, 503)
		return
	}
	if !allowPinnedCheckout(w, r, raw) {
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func (a Commerce) CloseCheckoutAttempt(w http.ResponseWriter, r *http.Request, requestId uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if requestId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	result, err := a.queries.CloseCheckoutAttempt(r.Context(), commercequeries.CloseCheckoutAttemptParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestKey: pgtype.UUID{Bytes: requestId, Valid: true},
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case result == -4:
		httpapi.WriteError(w, 403)
	case result == 0:
		httpapi.WriteError(w, 404)
	case result != 1:
		httpapi.WriteError(w, 503)
	default:
		httpapi.WriteJSON(w, 200, httpapi.CheckoutAttemptClosure{RequestId: requestId})
	}
}
