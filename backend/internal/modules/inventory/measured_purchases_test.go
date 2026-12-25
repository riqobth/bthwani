package inventory

import (
	"strings"
	"testing"
)

func TestMeasuredPurchaseCommands(t *testing.T) {
	const id = "11111111-1111-4111-8111-111111111111"
	const stock = "22222222-2222-4222-8222-222222222222"
	const order = "33333333-3333-4333-8333-333333333333"
	common := `"kind":"mass","requestId":"` + id + `","stockId":"` + stock + `","quantity":100`
	cases := []struct {
		action, fields string
		valid          bool
	}{
		{"create", `"supplierId":"` + order + `","supplier":"Supplier","unitEpoch":"0"`, true},
		{"receive", `"orderId":"` + order + `","reference":"delivery","branchId":null`, true},
		{"receive_lot", `"orderId":"` + order + `","reference":"delivery","branchId":"` + id + `","lotCode":"lot","expiresOn":null`, true},
		{"cancel", `"orderId":"` + order + `"`, true},
		{"reject", `"orderId":"` + order + `","reference":"delivery","reason":"damaged"`, true},
		{"create", `"supplierId":"` + order + `","supplier":"Supplier","unitEpoch":"01"`, false},
		{"create", `"supplierId":"` + order + `","supplier":"Supplier","unitEpoch":"9223372036854775808"`, false},
		{"receive", `"orderId":"` + order + `","reference":"delivery"`, false},
		{"receive_lot", `"orderId":"` + order + `","reference":"delivery","branchId":null,"lotCode":"lot","expiresOn":"2030-02-30"`, false},
		{"reject", `"orderId":"` + order + `","reference":"delivery","reason":" "`, false},
		{"cancel", `"orderId":"` + order + `","quantity":2`, false},
	}
	for _, tc := range cases {
		raw := `{"action":"` + tc.action + `",` + common + "," + tc.fields + "}"
		_, ok := parseMeasuredPurchase([]byte(raw))
		if ok != tc.valid {
			t.Errorf("%s: got %v", raw, ok)
		}
	}
	valid := `{"action":"cancel",` + common + `,"orderId":"` + order + `"}`
	for _, raw := range []string{
		strings.Replace(valid, `"quantity":100`, `"quantity":1e2`, 1),
		strings.Replace(valid, `"mass"`, `"area"`, 1),
		valid + "{}",
	} {
		if _, ok := parseMeasuredPurchase([]byte(raw)); ok {
			t.Errorf("accepted %s", raw)
		}
	}
}

func TestMeasuredPurchaseReceiptBindsLocation(t *testing.T) {
	const request = "11111111-1111-4111-8111-111111111111"
	const stock = "22222222-2222-4222-8222-222222222222"
	const order = "33333333-3333-4333-8333-333333333333"
	c, ok := parseMeasuredPurchase([]byte(`{"action":"receive","kind":"mass","requestId":"` + request +
		`","stockId":"` + stock + `","quantity":10,"orderId":"` + order + `","reference":"r","branchId":"` + request + `"}`))
	if !ok {
		t.Fatal("invalid command")
	}
	receipt := `{"requestId":"` + request + `","stockId":"` + stock + `","storeId":1,"itemId":2,"quantity":10,"reference":"r","unit":"غ","availableBefore":5,"availableAfter":15,"branchId":"` + request + `","locationStockId":"` + order + `"}`
	if !validMeasuredPurchaseResult([]byte(receipt), c, 1, 2) {
		t.Fatal("valid branch receipt rejected")
	}
	for _, bad := range []string{
		strings.Replace(receipt, `"locationStockId":"`+order, `"locationStockId":"`+stock, 1),
		strings.Replace(receipt, `"itemId":2`, `"itemId":3`, 1),
		strings.Replace(receipt, `"unit":"غ"`, `"unit":"مل"`, 1),
		strings.Replace(receipt, `"availableAfter":15`, `"availableAfter":16`, 1),
	} {
		if validMeasuredPurchaseResult([]byte(bad), c, 1, 2) {
			t.Errorf("accepted %s", bad)
		}
	}
}
