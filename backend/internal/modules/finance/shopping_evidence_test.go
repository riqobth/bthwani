package finance

import (
	"encoding/json"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestShoppingEvidenceValidation(t *testing.T) {
	item := map[string]any{
		"evidenceId": 10, "requestId": 7, "groupId": 4, "itemRevision": 3, "outcome": "delivered",
		"occurredAt": "2026-12-25T00:00:00Z", "quoteRevision": 2, "currency": "USD",
		"productMinor": 100, "internationalShipMinor": 20, "dutiesFeesMinor": 0,
		"localDeliveryMinor": 5, "purchaseAttemptId": 9, "hubReceiptId": 8, "settlementState": "policy_required",
	}
	encode := func(rows ...map[string]any) []byte {
		b, err := json.Marshal(map[string]any{"items": rows, "next": nil})
		if err != nil {
			t.Fatal(err)
		}
		return b
	}
	if _, ok := parseShoppingEvidence(encode(item), nil, false); !ok {
		t.Fatal("valid delivered evidence rejected")
	}
	if _, ok := parseShoppingEvidence(encode(item, item), nil, false); ok {
		t.Fatal("duplicate request accepted")
	}
	for _, field := range []string{"internationalShipMinor", "dutiesFeesMinor", "localDeliveryMinor"} {
		copy := make(map[string]any, len(item))
		for k, v := range item {
			copy[k] = v
		}
		copy[field] = nil
		if _, ok := parseShoppingEvidence(encode(copy), nil, false); ok {
			t.Errorf("null %s accepted as zero", field)
		}
		delete(copy, field)
		if _, ok := parseShoppingEvidence(encode(copy), nil, false); ok {
			t.Errorf("missing %s accepted as zero", field)
		}
	}
	if _, ok := parseShoppingEvidence([]byte(`{"items":[]}`), nil, false); ok {
		t.Fatal("missing cursor accepted")
	}
	for key, value := range map[string]any{
		"settlementState": "not_delivered", "currency": "usd", "productMinor": int64(9007199254740991),
		"requestId": 0, "occurredAt": "invalid", "address": "private",
	} {
		copy := make(map[string]any, len(item)+1)
		for k, v := range item {
			copy[k] = v
		}
		copy[key] = value
		if _, ok := parseShoppingEvidence(encode(copy), nil, false); ok {
			t.Errorf("invalid %s accepted", key)
		}
	}
	item["outcome"], item["settlementState"] = "returned", "not_delivered"
	if page, ok := parseShoppingEvidence(encode(item), nil, false); !ok || page.Items[0].SettlementState != httpapi.NotDelivered {
		t.Fatal("returned evidence rejected or treated as payable")
	}
	if _, ok := parseShoppingEvidence(encode(item), nil, true); ok {
		t.Fatal("returned evidence accepted in policy-required results")
	}
	item["outcome"], item["settlementState"] = "delivered", "policy_required"
	if _, ok := parseShoppingEvidence(encode(item), nil, true); !ok {
		t.Fatal("delivered policy-required evidence rejected")
	}
}
