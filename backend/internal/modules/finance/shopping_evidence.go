package finance

import (
	"bytes"
	"encoding/json"
	"errors"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func parseShoppingEvidence(raw []byte, before *int64, policyOnly bool) (httpapi.ShoppingFinanceEvidencePage, bool) {
	var page httpapi.ShoppingFinanceEvidencePage
	// Generated scalar fields cannot distinguish a missing or null amount from
	// a real zero. Check the wire shape before decoding those fields.
	var envelope map[string]json.RawMessage
	if json.Unmarshal(raw, &envelope) != nil || len(envelope) != 2 || envelope["next"] == nil || envelope["items"] == nil {
		return page, false
	}
	var rows []map[string]json.RawMessage
	if json.Unmarshal(envelope["items"], &rows) != nil || rows == nil {
		return page, false
	}
	required := []string{"evidenceId", "requestId", "groupId", "itemRevision", "outcome", "occurredAt",
		"quoteRevision", "currency", "productMinor", "internationalShipMinor", "dutiesFeesMinor", "localDeliveryMinor",
		"purchaseAttemptId", "hubReceiptId", "settlementState"}
	for _, row := range rows {
		if len(row) != len(required) {
			return page, false
		}
		for _, field := range required {
			if value := row[field]; value == nil || bytes.Equal(value, []byte("null")) {
				return page, false
			}
		}
	}
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&page) != nil || page.Items == nil || len(page.Items) > 50 {
		return page, false
	}
	var previous int64
	if before != nil {
		previous = *before
	}
	for _, item := range page.Items {
		if (policyOnly && item.SettlementState != httpapi.PolicyRequired) || !httpapi.ValidSafeID(item.EvidenceId) || (previous != 0 && item.EvidenceId >= previous) ||
			!httpapi.ValidSafeID(item.RequestId) ||
			!httpapi.ValidSafeID(item.GroupId) || !httpapi.ValidSafeID(item.ItemRevision) ||
			!httpapi.ValidSafeID(item.QuoteRevision) || !httpapi.ValidSafeID(item.PurchaseAttemptId) ||
			!httpapi.ValidSafeID(item.HubReceiptId) || item.OccurredAt.IsZero() ||
			len(item.Currency) != 3 || item.Currency[0] < 'A' || item.Currency[0] > 'Z' ||
			item.Currency[1] < 'A' || item.Currency[1] > 'Z' || item.Currency[2] < 'A' || item.Currency[2] > 'Z' ||
			item.ProductMinor < 1 ||
			!((item.Outcome == httpapi.ShoppingFinanceEvidenceOutcomeDelivered && item.SettlementState == httpapi.PolicyRequired) ||
				(item.Outcome == httpapi.ShoppingFinanceEvidenceOutcomeReturned && item.SettlementState == httpapi.NotDelivered)) {
			return page, false
		}
		total := int64(0)
		for _, amount := range []int64{item.ProductMinor, item.InternationalShipMinor, item.DutiesFeesMinor, item.LocalDeliveryMinor} {
			if amount < 0 || amount > 9007199254740991-total {
				return page, false
			}
			total += amount
		}
		previous = item.EvidenceId
	}
	if page.Next != nil && (len(page.Items) != 50 || *page.Next != previous) {
		return page, false
	}
	return page, true
}

func (a Finance) ListOperatorShoppingEvidence(w http.ResponseWriter, r *http.Request, _ httpapi.ListOperatorShoppingEvidenceParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	var before *int64
	policyOnly := false
	for key, values := range r.URL.Query() {
		if len(values) != 1 {
			httpapi.WriteError(w, 400)
			return
		}
		if key == "state" && values[0] == "policy_required" {
			policyOnly = true
			continue
		}
		if key != "before" {
			httpapi.WriteError(w, 400)
			return
		}
		n, err := strconv.ParseInt(values[0], 10, 64)
		if err != nil || !httpapi.ValidSafeID(n) || strconv.FormatInt(n, 10) != values[0] {
			httpapi.WriteError(w, 400)
			return
		}
		before = &n
	}
	cursor := pgtype.Int8{}
	if before != nil {
		cursor = pgtype.Int8{Int64: *before, Valid: true}
	}
	raw, err := a.queries.ListOperatorShoppingEvidence(r.Context(), queries.ListOperatorShoppingEvidenceParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeID: cursor, PolicyOnly: policyOnly,
	})
	if err != nil {
		var pgerr *pgconn.PgError
		if errors.As(err, &pgerr) && pgerr.Code == "42501" {
			httpapi.WriteError(w, 403)
		} else {
			httpapi.WriteError(w, 503)
		}
		return
	}
	page, valid := parseShoppingEvidence(raw, before, policyOnly)
	if !valid {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, page)
}
