package commerce

import (
	"encoding/json"
	"net/http/httptest"
	"testing"
)

func TestItemRemovalResponseValidation(t *testing.T) {
	valid := map[string]any{
		"proposalId": "11111111-1111-4111-8111-111111111111", "orderId": 7,
		"expectedRevision": "4", "itemIds": []int{2}, "reason": "غير متوفر",
		"state": "pending", "resultRevision": nil,
		"quote": map[string]any{"currentTotalMinor": 100, "newTotalMinor": 60, "subtotalMinor": 70,
			"discountMinor": 10, "currency": "SAR", "currentWalletMinor": 100, "newWalletMinor": 60,
			"currentCashMinor": 0, "newCashMinor": 0, "walletReleaseMinor": 40},
	}
	copyValue := func() map[string]any {
		b, _ := json.Marshal(valid)
		var v map[string]any
		_ = json.Unmarshal(b, &v)
		return v
	}
	tests := []struct {
		name string
		edit func(map[string]any)
		want int
	}{
		{"valid", func(v map[string]any) {}, 200},
		{"unpaid wallet", func(v map[string]any) { v["quote"].(map[string]any)["walletReleaseMinor"] = 0 }, 200},
		{"wrong order", func(v map[string]any) { v["orderId"] = 8 }, 503},
		{"invalid release", func(v map[string]any) { v["quote"].(map[string]any)["walletReleaseMinor"] = 3 }, 503},
		{"missing amount", func(v map[string]any) { delete(v["quote"].(map[string]any), "newCashMinor") }, 503},
		{"bad revision", func(v map[string]any) { v["expectedRevision"] = "04" }, 503},
		{"invalid consent", func(v map[string]any) { v["state"] = "accepted"; v["resultRevision"] = "6" }, 503},
		{"accepted", func(v map[string]any) { v["state"] = "accepted"; v["resultRevision"] = "5" }, 200},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			v := copyValue()
			tc.edit(v)
			raw, _ := json.Marshal(v)
			w := httptest.NewRecorder()
			writeItemRemoval(w, raw, nil, 7, false)
			if w.Code != tc.want || w.Header().Get("Cache-Control") != "no-store" {
				t.Fatalf("got %d, want %d", w.Code, tc.want)
			}
		})
	}
}

func TestItemRemovalRevision(t *testing.T) {
	for _, v := range []any{"", "0", "01", "-1", "+1", "9223372036854775808", 1, nil} {
		if _, ok := itemRemovalRevision(v); ok {
			t.Fatalf("accepted invalid revision %v", v)
		}
	}
	if n, ok := itemRemovalRevision("9223372036854775807"); !ok || n != 9223372036854775807 {
		t.Fatal("maximum revision rejected")
	}
}
