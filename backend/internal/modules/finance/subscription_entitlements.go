package finance

import (
	"encoding/json"
	"net/http"
	"regexp"
	"strings"
	"unicode"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var (
	subscriptionPlanCodePattern = regexp.MustCompile(`^[a-z0-9][a-z0-9_-]*$`)
	subscriptionCurrencyPattern = regexp.MustCompile(`^[A-Z]{3}$`)
)

func validSubscriptionLabel(raw string, minLen, maxLen int) (string, bool) {
	trimmed := strings.TrimSpace(raw)
	n := len([]rune(trimmed))
	if n < minLen || n > maxLen {
		return "", false
	}
	for _, r := range trimmed {
		if unicode.IsControl(r) {
			return "", false
		}
	}
	return trimmed, true
}

func validSubscriptionCurrency(raw string) bool {
	return subscriptionCurrencyPattern.MatchString(raw)
}

func validSubscriptionPlanCode(raw string) (string, bool) {
	trimmed := strings.TrimSpace(raw)
	if len(trimmed) < 2 || len(trimmed) > 64 || !subscriptionPlanCodePattern.MatchString(trimmed) {
		return "", false
	}
	return trimmed, true
}

func writeSubscriptionResult[T any](w http.ResponseWriter, raw []byte, err error) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var status int
	if json.Unmarshal(raw, &status) == nil {
		switch status {
		case 400, 403, 404, 409:
			httpapi.WriteError(w, status)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	var payload T
	if json.Unmarshal(raw, &payload) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, payload)
}

func (a Finance) ListServiceSubscriptions(w http.ResponseWriter, r *http.Request, params httpapi.ListServiceSubscriptionsParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	limit := int32(30)
	if params.Limit != nil {
		if *params.Limit < 1 || *params.Limit > 100 {
			httpapi.WriteError(w, 400)
			return
		}
		limit = int32(*params.Limit)
	}
	var before pgtype.Int8
	if params.Before != nil {
		if *params.Before < 1 || *params.Before > 9007199254740991 {
			httpapi.WriteError(w, 400)
			return
		}
		before = pgtype.Int8{Int64: *params.Before, Valid: true}
	}
	raw, err := a.queries.ListServiceSubscriptions(r.Context(), queries.ListServiceSubscriptionsParams{
		Subject:    pgtype.UUID{Bytes: subject, Valid: true},
		LimitCount: limit,
		BeforeID:   before,
	})
	writeSubscriptionResult[[]httpapi.ServiceSubscription](w, raw, err)
}

func (a Finance) CreateServiceSubscription(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(
		r.Body,
		2048,
		[]string{"requestId", "subscriberKind", "subscriberId", "planCode", "planLabel", "currency", "priceMinor"},
		[]string{"gracePeriodDays"},
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	request, okRequest := fields["requestId"].(string)
	requestID, validRequest := httpapi.ParseCanonicalUUID(request)
	if !okRequest || !validRequest {
		httpapi.WriteError(w, 400)
		return
	}
	kind, okKind := fields["subscriberKind"].(string)
	if !okKind || (kind != "store" && kind != "customer") {
		httpapi.WriteError(w, 400)
		return
	}
	subID, okID := httpapi.ParseStrictInt64(fields["subscriberId"], 1, 9_000_000_000_000_000)
	if !okID {
		httpapi.WriteError(w, 400)
		return
	}
	rawCode, okCode := fields["planCode"].(string)
	planCode, okCodeNorm := validSubscriptionPlanCode(rawCode)
	if !okCode || !okCodeNorm {
		httpapi.WriteError(w, 400)
		return
	}
	rawLabel, okLabel := fields["planLabel"].(string)
	planLabel, okLabelNorm := validSubscriptionLabel(rawLabel, 2, 120)
	if !okLabel || !okLabelNorm {
		httpapi.WriteError(w, 400)
		return
	}
	currency, okCurr := fields["currency"].(string)
	if !okCurr || !validSubscriptionCurrency(currency) {
		httpapi.WriteError(w, 400)
		return
	}
	priceMinor, okPrice := httpapi.ParseStrictInt64(fields["priceMinor"], 0, 9_000_000_000_000_000)
	if !okPrice {
		httpapi.WriteError(w, 400)
		return
	}
	graceDays := int32(7)
	if rawGrace, exists := fields["gracePeriodDays"]; exists {
		g, okG := httpapi.ParseStrictInt32(rawGrace, 1, 60)
		if !okG {
			httpapi.WriteError(w, 400)
			return
		}
		graceDays = g
	}
	raw, err := a.queries.CreateServiceSubscription(r.Context(), queries.CreateServiceSubscriptionParams{
		Subject:         pgtype.UUID{Bytes: subject, Valid: true},
		RequestID:       pgtype.UUID{Bytes: requestID, Valid: true},
		SubscriberKind:  kind,
		SubscriberID:    subID,
		PlanCode:        planCode,
		PlanLabel:       planLabel,
		Currency:        currency,
		PriceMinor:      priceMinor,
		GracePeriodDays: graceDays,
	})
	writeSubscriptionResult[httpapi.ServiceSubscription](w, raw, err)
}

func (a Finance) MarkSubscriptionInvoicePastDue(w http.ResponseWriter, r *http.Request, invoiceId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if invoiceId < 1 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 1024, "failureReason")
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	rawReason, okReason := fields["failureReason"].(string)
	reason, okNorm := validSubscriptionLabel(rawReason, 3, 240)
	if !okReason || !okNorm {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.MarkSubscriptionInvoicePastDue(r.Context(), queries.MarkSubscriptionInvoicePastDueParams{
		Subject:       pgtype.UUID{Bytes: subject, Valid: true},
		InvoiceID:     invoiceId,
		FailureReason: reason,
	})
	writeSubscriptionResult[httpapi.ServiceSubscription](w, raw, err)
}

func (a Finance) MarkSubscriptionInvoicePaid(w http.ResponseWriter, r *http.Request, invoiceId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if invoiceId < 1 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.MarkSubscriptionInvoicePaid(r.Context(), queries.MarkSubscriptionInvoicePaidParams{
		Subject:   pgtype.UUID{Bytes: subject, Valid: true},
		InvoiceID: invoiceId,
	})
	writeSubscriptionResult[httpapi.ServiceSubscription](w, raw, err)
}

func (a Finance) SuspendExpiredGraceSubscription(w http.ResponseWriter, r *http.Request, subscriptionId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if subscriptionId < 1 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 512, "expectedRevision")
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	rev, okRev := httpapi.ParseStrictInt32(fields["expectedRevision"], 1, 1_000_000_000)
	if !okRev {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SuspendExpiredGraceSubscription(r.Context(), queries.SuspendExpiredGraceSubscriptionParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		SubscriptionID:   subscriptionId,
		ExpectedRevision: rev,
	})
	writeSubscriptionResult[httpapi.ServiceSubscription](w, raw, err)
}
