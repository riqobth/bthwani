package commerce

import (
	"bytes"
	"encoding/json"
	"net/http"
	"sort"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// Canonicalize line ordering, not the reviewed values or original identity.
func checkoutBody(input httpapi.CreateOrderInput) ([]byte, error) {
	sort.Slice(input.Items, func(i, j int) bool { return input.Items[i].ItemId < input.Items[j].ItemId })
	return json.Marshal(input)
}

// Validate the reviewed intent's own arithmetic before persisting it. Current
// availability and price are still revalidated by order creation.
func validReviewedCheckout(input httpapi.CreateOrderInput) bool {
	if len(input.Items) == 0 || input.Items[0].Expected == nil {
		return false
	}
	currency := input.Items[0].Expected.Currency
	var total int64
	for _, item := range input.Items {
		if item.Expected == nil || item.Expected.Currency != currency || item.Quantity < 1 {
			return false
		}
		if item.Expected.PriceMinor < 0 || item.Expected.PriceMinor > (9007199254740991-total)/int64(item.Quantity) {
			return false
		}
		total += item.Expected.PriceMinor * int64(item.Quantity)
	}
	if input.HandoverMethod != nil && *input.HandoverMethod == httpapi.HandoverMethodDelivery && total == 0 {
		return false
	}
	return true
}

func (a Commerce) SaveCheckoutAttempt(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, _, _, ok := decodeCreateOrder(r.Body)
	if !ok || !validReviewedCheckout(input) {
		httpapi.WriteError(w, 400)
		return
	}
	reviewed, err := checkoutBody(input)
	if err != nil || len(reviewed) > 65536 {
		httpapi.WriteError(w, 400)
		return
	}
	result, err := a.queries.SaveCheckoutAttempt(r.Context(), commercequeries.SaveCheckoutAttemptParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestKey: pgtype.UUID{Bytes: input.RequestId, Valid: true}, Reviewed: reviewed,
	})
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
		IncludeHandover: params.IncludeHandover != nil && *params.IncludeHandover,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if bytes.Equal(raw, []byte("null")) {
		httpapi.WriteError(w, 404)
		return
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
