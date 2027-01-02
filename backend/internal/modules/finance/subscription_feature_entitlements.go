package finance

import (
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// SubscriptionFeatureEntitlementDTO mirrors finance.subscription_feature_entitlement_json
// and packages/api-client/src/domains/finance/subscription-features.ts.
type SubscriptionFeatureEntitlementDTO struct {
	FeatureCode      string  `json:"featureCode"`
	Kind             string  `json:"kind"`
	Available        bool    `json:"available"`
	FreeQuota        *int64  `json:"freeQuota"`
	UsedCount        int64   `json:"usedCount"`
	OverageRateBps   *int32  `json:"overageRateBps"`
	OverageUnitMinor *int64  `json:"overageUnitMinor"`
	OverageCurrency  *string `json:"overageCurrency"`
}

func parseSubscriptionFeatureEntitlementInput(fields map[string]any) (queries.UpsertSubscriptionFeatureEntitlementParams, bool) {
	var out queries.UpsertSubscriptionFeatureEntitlementParams

	rawCode, okCode := fields["featureCode"].(string)
	code, okCodeNorm := validSubscriptionPlanCode(rawCode)
	if !okCode || !okCodeNorm {
		return out, false
	}
	kind, okKind := fields["kind"].(string)
	if !okKind || (kind != "metered" && kind != "capacity" && kind != "toggle") {
		return out, false
	}
	available, okAvail := fields["available"].(bool)
	if !okAvail {
		return out, false
	}

	out.FeatureCode = code
	out.Kind = kind
	out.Available = available

	if rawQuota, exists := fields["freeQuota"]; exists && rawQuota != nil {
		q, okQ := httpapi.ParseStrictInt64(rawQuota, 0, 9_007_199_254_740_991)
		if !okQ {
			return out, false
		}
		out.FreeQuota = pgtype.Int8{Int64: q, Valid: true}
	}

	if rawUsed, exists := fields["usedCount"]; exists && rawUsed != nil {
		u, okU := httpapi.ParseStrictInt64(rawUsed, 0, 9_007_199_254_740_991)
		if !okU {
			return out, false
		}
		out.UsedCount = u
	}

	if rawBps, exists := fields["overageRateBps"]; exists && rawBps != nil {
		b, okB := httpapi.ParseStrictInt32(rawBps, 0, 10000)
		if !okB {
			return out, false
		}
		out.OverageRateBps = pgtype.Int4{Int32: b, Valid: true}
	}

	if rawUnit, exists := fields["overageUnitMinor"]; exists && rawUnit != nil {
		m, okM := httpapi.ParseStrictInt64(rawUnit, 0, 9_007_199_254_740_991)
		if !okM {
			return out, false
		}
		out.OverageUnitMinor = pgtype.Int8{Int64: m, Valid: true}
	}

	if rawCurr, exists := fields["overageCurrency"]; exists && rawCurr != nil {
		c, okC := rawCurr.(string)
		if !okC || !validSubscriptionCurrency(c) {
			return out, false
		}
		out.OverageCurrency = pgtype.Text{String: c, Valid: true}
	}

	if out.OverageUnitMinor.Valid != out.OverageCurrency.Valid {
		return out, false
	}
	if kind == "toggle" && (out.FreeQuota.Valid || out.UsedCount != 0 || out.OverageRateBps.Valid || out.OverageUnitMinor.Valid || out.OverageCurrency.Valid) {
		return out, false
	}
	if kind == "capacity" && (out.OverageRateBps.Valid || out.OverageUnitMinor.Valid || out.OverageCurrency.Valid) {
		return out, false
	}

	return out, true
}

// ListSubscriptionFeatureEntitlements returns feature entitlements for a subscription.
// Authorized for active operators and for owning merchants of store subscriptions.
func (a Finance) ListSubscriptionFeatureEntitlements(w http.ResponseWriter, r *http.Request, subscriptionId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(subscriptionId) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ListSubscriptionFeatureEntitlements(r.Context(), queries.ListSubscriptionFeatureEntitlementsParams{
		Subject:        pgtype.UUID{Bytes: subject, Valid: true},
		SubscriptionID: subscriptionId,
	})
	w.Header().Set("Cache-Control", "no-store")
	writeSubscriptionResult[[]SubscriptionFeatureEntitlementDTO](w, raw, err)
}

// UpsertSubscriptionFeatureEntitlement creates or updates a feature entitlement on a subscription.
// Operator-only.
func (a Finance) UpsertSubscriptionFeatureEntitlement(w http.ResponseWriter, r *http.Request, subscriptionId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(subscriptionId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(
		r.Body,
		2048,
		[]string{"featureCode", "kind", "available"},
		[]string{"freeQuota", "usedCount", "overageRateBps", "overageUnitMinor", "overageCurrency"},
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	params, okInput := parseSubscriptionFeatureEntitlementInput(fields)
	if !okInput {
		httpapi.WriteError(w, 400)
		return
	}
	params.Subject = pgtype.UUID{Bytes: subject, Valid: true}
	params.SubscriptionID = subscriptionId
	raw, err := a.queries.UpsertSubscriptionFeatureEntitlement(r.Context(), params)
	w.Header().Set("Cache-Control", "no-store")
	writeSubscriptionResult[SubscriptionFeatureEntitlementDTO](w, raw, err)
}
