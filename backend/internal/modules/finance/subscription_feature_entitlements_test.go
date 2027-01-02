package finance

import (
	"encoding/json"
	"testing"
)

func TestParseSubscriptionFeatureEntitlementInput(t *testing.T) {
	t.Run("metered with regional YER-SANAA overage succeeds", func(t *testing.T) {
		got, ok := parseSubscriptionFeatureEntitlementInput(map[string]any{
			"featureCode":      "monthly_orders",
			"kind":             "metered",
			"available":        true,
			"freeQuota":        json.Number("100"),
			"usedCount":        json.Number("12"),
			"overageUnitMinor": json.Number("500"),
			"overageCurrency":  "YER-SANAA",
		})
		if !ok {
			t.Fatal("expected valid metered input")
		}
		if got.FeatureCode != "monthly_orders" || got.Kind != "metered" || got.FreeQuota.Int64 != 100 || got.OverageCurrency.String != "YER-SANAA" {
			t.Fatalf("unexpected result: %+v", got)
		}
	})

	t.Run("metered rejects unpaired overage currency", func(t *testing.T) {
		_, ok := parseSubscriptionFeatureEntitlementInput(map[string]any{
			"featureCode":      "monthly_orders",
			"kind":             "metered",
			"available":        true,
			"overageUnitMinor": json.Number("500"),
		})
		if ok {
			t.Fatal("expected unpaired overageUnitMinor to be rejected")
		}
	})

	t.Run("capacity rejects overage pricing", func(t *testing.T) {
		_, ok := parseSubscriptionFeatureEntitlementInput(map[string]any{
			"featureCode":    "staff_seats",
			"kind":           "capacity",
			"available":      true,
			"freeQuota":      json.Number("5"),
			"overageRateBps": json.Number("100"),
		})
		if ok {
			t.Fatal("expected capacity overageRateBps to be rejected")
		}
	})

	t.Run("toggle rejects quota and usage", func(t *testing.T) {
		_, ok := parseSubscriptionFeatureEntitlementInput(map[string]any{
			"featureCode": "priority_support",
			"kind":        "toggle",
			"available":   true,
			"freeQuota":   json.Number("1"),
		})
		if ok {
			t.Fatal("expected toggle freeQuota to be rejected")
		}
	})

	t.Run("toggle accepts clean flag", func(t *testing.T) {
		got, ok := parseSubscriptionFeatureEntitlementInput(map[string]any{
			"featureCode": "priority_support",
			"kind":        "toggle",
			"available":   true,
		})
		if !ok {
			t.Fatal("expected valid toggle input")
		}
		if !got.Available || got.FreeQuota.Valid || got.UsedCount != 0 {
			t.Fatalf("unexpected toggle result: %+v", got)
		}
	})
}
