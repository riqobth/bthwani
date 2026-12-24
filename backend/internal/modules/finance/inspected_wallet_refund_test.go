package finance

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestInspectedRefundBindsReadbackAndAcknowledgement(t *testing.T) {
	version := strings.Repeat("a", 64)
	requestID := "12345678-1234-4234-8234-123456789012"
	preview := map[string]any{
		"status": "eligible", "orderId": 19, "itemId": 3, "currency": "USD",
		"amountMinor": 100, "walletMinor": 100, "cashMinor": 0, "merchantMinor": 95,
		"platformMinor": 5, "holdEntryId": 7, "settlementEntryId": 8, "evidenceVersion": version,
	}
	receipt := map[string]any{}
	for k, v := range preview {
		receipt[k] = v
	}
	receipt["status"], receipt["requestId"], receipt["reason"] = "recorded", requestID, "full_return_verified"
	receipt["refundEntryId"], receipt["recordedAt"] = 9, "2026-12-17T01:00:00Z"
	for _, tc := range []struct {
		name   string
		base   map[string]any
		change map[string]any
		write  bool
		want   int
	}{
		{"eligible preview", preview, nil, false, 200},
		{"recorded receipt", receipt, nil, true, 200},
		{"wrong order", preview, map[string]any{"orderId": 20}, false, 503},
		{"wrong item", receipt, map[string]any{"itemId": 4}, true, 503},
		{"wrong request", receipt, map[string]any{"requestId": "12345678-1234-4234-8234-123456789013"}, true, 503},
		{"wrong version", receipt, map[string]any{"evidenceVersion": strings.Repeat("b", 64)}, true, 503},
		{"preview cannot acknowledge write", preview, nil, true, 503},
		{"unbalanced amounts", receipt, map[string]any{"platformMinor": 6}, true, 503},
		{"same journal entry", receipt, map[string]any{"refundEntryId": 7}, true, 503},
		{"invalid status", preview, map[string]any{"status": "unknown"}, false, 503},
	} {
		t.Run(tc.name, func(t *testing.T) {
			payload := map[string]any{}
			for k, v := range tc.base {
				payload[k] = v
			}
			for k, v := range tc.change {
				payload[k] = v
			}
			raw, err := json.Marshal(payload)
			if err != nil {
				t.Fatal(err)
			}
			q := &evidenceQuery{data: string(raw)}
			api := evidenceFinance(q)
			w := httptest.NewRecorder()
			if tc.write {
				body := `{"requestId":"` + requestID + `","version":"` + version + `","reason":"full_return_verified"}`
				r := httptest.NewRequest(http.MethodPut, "/", strings.NewReader(body))
				r.Header.Set("Content-Type", "application/json")
				api.RecordInspectedWalletRefund(w, r, 19, 3)
			} else {
				api.GetOperatorInspectedWalletRefund(w, httptest.NewRequest(http.MethodGet, "/", nil), 19, 3)
			}
			if w.Code != tc.want || q.calls != 1 {
				t.Fatalf("got %d with %d queries", w.Code, q.calls)
			}
		})
	}
}

func TestInspectedWalletRefundRejectsInvalidCommands(t *testing.T) {
	subject := uuid.MustParse("12345678-1234-4234-8234-123456789012")
	a := Finance{requireOperator: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return subject, true }}
	version := strings.Repeat("a", 64)
	for _, body := range []string{
		`{}`,
		`{"requestId":"00000000-0000-0000-0000-000000000000","version":"` + version + `","reason":"full_return_verified"}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","version":"bad","reason":"full_return_verified"}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","version":"` + version + `","reason":"other"}`,
		`{"requestId":"12345678-1234-4234-8234-123456789012","version":"` + version + `","reason":"full_return_verified","amountMinor":"1"}`,
	} {
		r := httptest.NewRequest(http.MethodPut, "/", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		a.RecordInspectedWalletRefund(w, r, 1, 2)
		if w.Code != http.StatusBadRequest {
			t.Fatalf("got %d for %s", w.Code, body)
		}
	}
}

func TestPartialInspectedRefundAndRoleReadbacks(t *testing.T) {
	version := strings.Repeat("b", 64)
	requestID := "12345678-1234-4234-8234-123456789012"
	subject := uuid.MustParse(requestID)
	preview := map[string]any{
		"status": "eligible", "orderId": 19, "itemId": 3, "currency": "USD",
		"amountMinor": 1, "walletMinor": 1, "cashMinor": 0, "merchantMinor": 0,
		"platformMinor": 1, "holdEntryId": 7, "settlementEntryId": 8, "evidenceVersion": version,
		"soldQuantity": 3, "returnedQuantity": 1,
	}
	receipt := map[string]any{}
	for k, v := range preview {
		receipt[k] = v
	}
	receipt["status"], receipt["requestId"], receipt["reason"] = "recorded", requestID, "partial_return_verified"
	receipt["refundEntryId"], receipt["recordedAt"] = 9, "2026-12-17T01:00:00Z"
	readback := map[string]any{
		"status": "recorded", "orderId": 19, "itemId": 3, "currency": "USD",
		"amountMinor": 1, "refundEntryId": 9, "recordedAt": "2026-12-17T01:00:00Z",
		"soldQuantity": 3, "returnedQuantity": 1,
	}
	for _, tc := range []struct {
		name    string
		base    map[string]any
		change  map[string]any
		handler string
		want    int
	}{
		{"partial preview", preview, nil, "operator", 200},
		{"partial write", receipt, nil, "write", 200},
		{"partial customer", readback, nil, "customer", 200},
		{"partial merchant", readback, nil, "merchant", 200},
		{"excess quantity", preview, map[string]any{"returnedQuantity": 4}, "operator", 503},
		{"wrong reason", receipt, map[string]any{"reason": "full_return_verified"}, "write", 503},
		{"wrong readback order", readback, map[string]any{"orderId": 20}, "customer", 503},
		{"private fields in readback", readback, map[string]any{"requestId": requestID}, "merchant", 503},
		{"null zero field", preview, map[string]any{"cashMinor": nil}, "operator", 503},
	} {
		t.Run(tc.name, func(t *testing.T) {
			payload := map[string]any{}
			for k, v := range tc.base {
				payload[k] = v
			}
			for k, v := range tc.change {
				payload[k] = v
			}
			raw, err := json.Marshal(payload)
			if err != nil {
				t.Fatal(err)
			}
			q := &evidenceQuery{data: string(raw)}
			api := evidenceFinance(q)
			api.requireLinkedSubject = func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return subject, true }
			w := httptest.NewRecorder()
			r := httptest.NewRequest(http.MethodGet, "/", nil)
			switch tc.handler {
			case "operator":
				api.GetOperatorPartialInspectedWalletRefund(w, r, 19, 3)
			case "customer":
				api.GetCustomerPartialInspectedWalletRefund(w, r, 19, 3)
			case "merchant":
				api.GetMerchantPartialInspectedWalletRefund(w, r, 19, 3)
			case "write":
				body := `{"requestId":"` + requestID + `","version":"` + version + `","reason":"partial_return_verified"}`
				r = httptest.NewRequest(http.MethodPut, "/", strings.NewReader(body))
				r.Header.Set("Content-Type", "application/json")
				api.RecordPartialInspectedWalletRefund(w, r, 19, 3)
			}
			if w.Code != tc.want || q.calls != 1 {
				t.Fatalf("got %d with %d queries", w.Code, q.calls)
			}
		})
	}
}
