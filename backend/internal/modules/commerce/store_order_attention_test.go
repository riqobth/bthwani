package commerce

import "testing"

func TestParseStoreOrderAttention(t *testing.T) {
	const valid = `{"storeId":7,"asOf":"2026-12-25T12:00:00Z","more":false,"items":[{"orderId":3,"reason":"accept"},{"orderId":8,"reason":"accept"},{"orderId":2,"reason":"report"}]}`
	if _, ok := parseStoreOrderAttention([]byte(valid), 7); !ok {
		t.Fatal("valid attention rejected")
	}
	for _, raw := range []string{
		`null`,
		`{"storeId":7,"asOf":"2026-12-25T12:00:00Z","more":true,"items":[{"orderId":1,"reason":"accept"},{"orderId":2,"reason":"accept"},{"orderId":3,"reason":"accept"},{"orderId":4,"reason":"accept"}]}`,
		`{"storeId":7,"asOf":"2026-12-25T12:00:00Z","more":false,"items":[{"orderId":1,"reason":"accept"},{"orderId":2,"reason":"accept"},{"orderId":3,"reason":"accept"},{"orderId":4,"reason":"accept"},{"orderId":5,"reason":"accept"},{"orderId":6,"reason":"accept"}]}`,
		`{"storeId":7,"asOf":"2026-12-25T12:00:00Z","more":false,"items":[{"orderId":0,"reason":"accept"}]}`,
		`{"storeId":7,"asOf":"2026-12-25T12:00:00Z","more":null,"items":[]}`,
		`{"storeId":7,"asOf":"2026-12-25T12:00:00Z","more":false,"items":[{"orderId":1,"reason":"accept","private":1}]}`,
		`{"storeId":8,"asOf":"2026-12-25T12:00:00Z","more":false,"items":[]}`,
		`{"storeId":7,"asOf":"2026-12-25T12:00:00Z","items":[]}`,
		`{"storeId":7,"asOf":"2026-12-25T12:00:00Z","more":true,"items":[]}`,
		`{"storeId":7,"asOf":"2026-12-25T12:00:00Z","more":false,"items":null}`,
		`{"storeId":7,"asOf":"bad","more":false,"items":[]}`,
		`{"storeId":7,"asOf":"2026-12-25T12:00:00Z","more":false,"items":[{"orderId":3,"reason":"unknown"}]}`,
		`{"storeId":7,"asOf":"2026-12-25T12:00:00Z","more":false,"items":[{"orderId":3,"reason":"accept"},{"orderId":3,"reason":"report"}]}`,
		`{"storeId":7,"asOf":"2026-12-25T12:00:00Z","more":false,"items":[{"orderId":3,"reason":"report"},{"orderId":4,"reason":"accept"}]}`,
		`{"storeId":7,"asOf":"2026-12-25T12:00:00Z","more":false,"items":[{"orderId":8,"reason":"accept"},{"orderId":3,"reason":"accept"}]}`,
	} {
		if _, ok := parseStoreOrderAttention([]byte(raw), 7); ok {
			t.Errorf("invalid attention accepted: %s", raw)
		}
	}
}
