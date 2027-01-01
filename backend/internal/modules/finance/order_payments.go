package finance

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type orderPaymentTerms struct {
	Revision   string `json:"revision"`
	TotalMinor int64  `json:"totalMinor"`
	Currency   string `json:"currency"`
}

type orderPayInput struct {
	RequestId uuid.UUID
	Terms     *orderPaymentTerms
}

func validPaymentRevision(revision string) bool {
	n, err := strconv.ParseInt(revision, 10, 64)
	return err == nil && n > 0 && strconv.FormatInt(n, 10) == revision
}

// Retain the nested object as raw JSON so duplicate or unknown term fields
// cannot be silently collapsed by encoding/json.
func decodeOrderPay(body io.Reader) (orderPayInput, bool) {
	var out orderPayInput
	raw, err := io.ReadAll(io.LimitReader(body, 4097))
	if err != nil || len(raw) > 4096 {
		return out, false
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	if token, err := dec.Token(); err != nil || token != json.Delim('{') {
		return out, false
	}
	fields := make(map[string]json.RawMessage, 2)
	for dec.More() {
		token, err := dec.Token()
		key, ok := token.(string)
		if err != nil || !ok || (key != "requestId" && key != "terms") {
			return out, false
		}
		if _, exists := fields[key]; exists {
			return out, false
		}
		var value json.RawMessage
		if dec.Decode(&value) != nil {
			return out, false
		}
		fields[key] = value
	}
	if token, err := dec.Token(); err != nil || token != json.Delim('}') {
		return out, false
	}
	if _, err := dec.Token(); err != io.EOF {
		return out, false
	}
	var request string
	if json.Unmarshal(fields["requestId"], &request) != nil {
		return out, false
	}
	requestID, validRequest := httpapi.ParseNonNilUUID(request)
	if !validRequest {
		return out, false
	}
	out.RequestId = requestID
	if rawTerms, present := fields["terms"]; present {
		values, ok := httpapi.DecodeObjectFields(bytes.NewReader(rawTerms), 1024, "revision", "totalMinor", "currency")
		revision, revisionOK := values["revision"].(string)
		currency, currencyOK := values["currency"].(string)
		amount, amountOK := httpapi.ParseStrictInt64(values["totalMinor"], 1, 9007199254740991)
		if !ok || !revisionOK || !validPaymentRevision(revision) || !currencyOK ||
			!httpapi.ValidCurrencyCodeSyntax(currency) || !amountOK {
			return out, false
		}
		out.Terms = &orderPaymentTerms{Revision: revision, TotalMinor: amount, Currency: currency}
	}
	return out, true
}

func (a Finance) PayCustomerOrder(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, ok := decodeOrderPay(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	var entryID int64
	var err error
	linked := pgtype.UUID{Bytes: subject, Valid: true}
	if input.Terms == nil {
		entryID, err = a.queries.ReadActiveOrderPayment(r.Context(), financequeries.ReadActiveOrderPaymentParams{
			Subject: linked, TargetOrder: id, RequestKey: pgtype.UUID{Bytes: input.RequestId, Valid: true},
		})
	} else {
		revision, _ := strconv.ParseInt(input.Terms.Revision, 10, 64)
		entryID, err = a.queries.HoldOrderPaymentFenced(r.Context(), financequeries.HoldOrderPaymentFencedParams{
			Subject: linked, TargetOrder: id, RequestKey: pgtype.UUID{Bytes: input.RequestId, Valid: true},
			ExpectedRevision: revision, ExpectedAmount: input.Terms.TotalMinor, ExpectedCurrency: input.Terms.Currency,
		})
	}
	code, isPG := httpapi.PGErrorCode(err)
	safetyConflict := isPG && code == "BS002"
	switch {
	case safetyConflict:
		httpapi.WriteError(w, 409)
	case err != nil:
		httpapi.WriteError(w, 503)
	case entryID == 0:
		httpapi.WriteError(w, 404)
	case entryID == -3:
		httpapi.WriteJSON(w, 409, httpapi.Error{Code: httpapi.ErrorCodeInsufficientWalletBalance})
	case entryID < 0:
		httpapi.WriteError(w, 409)
	default:
		// A returned journal ID alone cannot establish a valid hold on replay.
		// Read the Finance-owned posting evidence before reporting success.
		if input.Terms != nil {
			raw, readErr := a.queries.ReadOrderPaymentAttempt(r.Context(), financequeries.ReadOrderPaymentAttemptParams{
				Subject: linked, TargetOrder: id, RequestKey: pgtype.UUID{Bytes: input.RequestId, Valid: true},
			})
			attempt, valid := decodeOrderPaymentAttempt(raw, id, input.RequestId)
			if readErr != nil || !matchesOrderHoldAttempt(attempt, valid, entryID, *input.Terms) {
				httpapi.WriteError(w, 503)
				return
			}
		}
		a.respondLedgerEntry(w, r, entryID)
	}
}

type orderPaymentAttempt struct {
	OrderID           int64              `json:"orderId"`
	RequestID         uuid.UUID          `json:"requestId"`
	State             string             `json:"state"`
	Terms             *orderPaymentTerms `json:"terms"`
	HoldEntryID       *int64             `json:"holdEntryId"`
	ReleaseEntryID    *int64             `json:"releaseEntryId"`
	SettlementEntryID *int64             `json:"settlementEntryId"`
}

func matchesOrderHoldAttempt(attempt orderPaymentAttempt, valid bool, entryID int64, terms orderPaymentTerms) bool {
	return valid && attempt.Terms != nil && *attempt.Terms == terms &&
		attempt.HoldEntryID != nil && *attempt.HoldEntryID == entryID &&
		(attempt.State == "held" || attempt.State == "released" || attempt.State == "settled")
}

func validOrderPaymentAttempt(p orderPaymentAttempt, id int64, request uuid.UUID) bool {
	if p.OrderID != id || p.RequestID != request {
		return false
	}
	if p.State == "absent" {
		return p.Terms == nil && p.HoldEntryID == nil && p.ReleaseEntryID == nil && p.SettlementEntryID == nil
	}
	if p.Terms == nil || !validPaymentRevision(p.Terms.Revision) || !httpapi.ValidSafeID(p.Terms.TotalMinor) ||
		!httpapi.ValidCurrencyCodeSyntax(p.Terms.Currency) || p.HoldEntryID == nil || !httpapi.ValidSafeID(*p.HoldEntryID) {
		return false
	}
	switch p.State {
	case "held":
		return p.ReleaseEntryID == nil && p.SettlementEntryID == nil
	case "released":
		return p.ReleaseEntryID != nil && httpapi.ValidSafeID(*p.ReleaseEntryID) && *p.ReleaseEntryID != *p.HoldEntryID && p.SettlementEntryID == nil
	case "settled":
		return p.SettlementEntryID != nil && httpapi.ValidSafeID(*p.SettlementEntryID) && *p.SettlementEntryID != *p.HoldEntryID && p.ReleaseEntryID == nil
	default:
		return false
	}
}

func decodeOrderPaymentAttempt(raw []byte, id int64, request uuid.UUID) (orderPaymentAttempt, bool) {
	var result orderPaymentAttempt
	var fields map[string]json.RawMessage
	if json.Unmarshal(raw, &fields) != nil || len(fields) != 7 {
		return result, false
	}
	for _, key := range []string{"orderId", "requestId", "state", "terms", "holdEntryId", "releaseEntryId", "settlementEntryId"} {
		if _, ok := fields[key]; !ok {
			return result, false
		}
	}
	if string(fields["terms"]) != "null" {
		var terms map[string]json.RawMessage
		if json.Unmarshal(fields["terms"], &terms) != nil || len(terms) != 3 ||
			terms["revision"] == nil || terms["totalMinor"] == nil || terms["currency"] == nil {
			return result, false
		}
	}
	if json.Unmarshal(raw, &result) != nil || !validOrderPaymentAttempt(result, id, request) {
		return result, false
	}
	return result, true
}

func (a Finance) GetCustomerOrderPaymentAttempt(w http.ResponseWriter, r *http.Request, id int64, requestID uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || requestID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadOrderPaymentAttempt(r.Context(), financequeries.ReadOrderPaymentAttemptParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: id, RequestKey: pgtype.UUID{Bytes: requestID, Valid: true},
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "503":
		httpapi.WriteError(w, 503)
		return
	}
	result, ok := decodeOrderPaymentAttempt(raw, id, requestID)
	if !ok {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}

func (a Finance) RefundOrderHold(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	entryID, err := a.queries.ReleaseOrderHold(r.Context(), financequeries.ReleaseOrderHoldParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		TargetOrder: id,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case entryID == 0:
		httpapi.WriteError(w, 404)
	case entryID < 0:
		httpapi.WriteError(w, 409)
	default:
		a.respondLedgerEntry(w, r, entryID)
	}
}
