package inventory

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestMeasuredStockCommandStrictUnion(t *testing.T) {
	const request = "11111111-1111-4111-8111-111111111111"
	const stock = "22222222-2222-4222-8222-222222222222"
	const branch = "33333333-3333-4333-8333-333333333333"
	const lot = "44444444-4444-4444-8444-444444444444"
	common := `"kind":"mass","requestId":"` + request + `"`
	cases := []struct {
		name, action, fields string
		valid                bool
	}{
		{"receive", "receive", `"stockId":"` + stock + `","quantity":1000,"reference":"invoice-1"`, true},
		{"lot with expiry", "receive_lot", `"stockId":"` + stock + `","quantity":1,"reference":"invoice-2","code":"lot-A","expiresOn":"2030-01-31"`, true},
		{"lot without expiry", "receive_lot", `"stockId":"` + stock + `","quantity":1,"reference":"invoice-2","code":"lot-A","expiresOn":null`, true},
		{"transfer", "transfer", `"branchId":"` + branch + `","direction":"from_branch","quantity":2147483647,"revision":"9223372036854775807"`, true},
		{"central count", "count_central", `"stockId":"` + stock + `","expectedMovement":"1","physicalQty":0,"reason":"جرد"`, true},
		{"branch count", "count_branch", `"stockId":"` + stock + `","branchId":"` + branch + `","expectedMovement":"2","physicalQty":12,"reason":"جرد"`, true},
		{"lot count", "count_lot", `"stockId":"` + stock + `","lotId":"` + lot + `","expectedMovement":"2","physicalQty":12,"reason":"جرد"`, true},
		{"untracked count", "count_lot", `"stockId":"` + stock + `","lotId":null,"expectedMovement":"2","physicalQty":0,"reason":"جرد"`, true},
		{"adjust", "adjust_lot", `"stockId":"` + stock + `","lotId":"` + lot + `","expectedQuantity":4,"quantity":3,"reason":"damaged"`, true},
		{"fraction", "receive", `"stockId":"` + stock + `","quantity":1.5,"reference":"r"`, false},
		{"exponent", "receive", `"stockId":"` + stock + `","quantity":1e2,"reference":"r"`, false},
		{"too large", "receive", `"stockId":"` + stock + `","quantity":2147483648,"reference":"r"`, false},
		{"zero", "receive", `"stockId":"` + stock + `","quantity":0,"reference":"r"`, false},
		{"missing expiry", "receive_lot", `"stockId":"` + stock + `","quantity":1,"reference":"r","code":"A"`, false},
		{"invalid date", "receive_lot", `"stockId":"` + stock + `","quantity":1,"reference":"r","code":"A","expiresOn":"2030-02-30"`, false},
		{"bad direction", "transfer", `"branchId":"` + branch + `","direction":"sideways","quantity":1,"revision":"1"`, false},
		{"noncanonical revision", "transfer", `"branchId":"` + branch + `","direction":"to_branch","quantity":1,"revision":"01"`, false},
		{"blank reason", "count_central", `"stockId":"` + stock + `","expectedMovement":"1","physicalQty":0,"reason":""`, false},
		{"duplicate", "receive", `"stockId":"` + stock + `","quantity":1,"quantity":2,"reference":"r"`, false},
		{"extra", "receive", `"stockId":"` + stock + `","quantity":1,"reference":"r","code":"A"`, false},
		{"too much adjustment", "adjust_lot", `"stockId":"` + stock + `","lotId":"` + lot + `","expectedQuantity":1,"quantity":2,"reason":"damaged"`, false},
		{"invalid adjustment", "adjust_lot", `"stockId":"` + stock + `","lotId":"` + lot + `","expectedQuantity":2,"quantity":1,"reason":"other"`, false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			raw := `{"action":"` + tc.action + `",` + common + `,` + tc.fields + `}`
			c, ok := parseMeasuredCommand([]byte(raw))
			if ok != tc.valid {
				t.Fatalf("got %v for %s", ok, raw)
			}
			if ok && (c.action != tc.action || c.kind != "mass") {
				t.Fatalf("bad parsed command: %+v", c)
			}
		})
	}
	for _, raw := range []string{`{"action":"receive","action":"receive",` + common + `,"stockId":"` + stock + `","quantity":1,"reference":"r"}`,
		`{"action":"receive","kind":"area","requestId":"` + request + `","stockId":"` + stock + `","quantity":1,"reference":"r"}`,
		`{"action":"receive",` + common + `,"stockId":"` + stock + `","quantity":1,"reference":"r"}{}`} {
		if _, ok := parseMeasuredCommand([]byte(raw)); ok {
			t.Fatalf("accepted %s", raw)
		}
	}
}

func TestMeasuredReceiptBoundToCommand(t *testing.T) {
	const request = "11111111-1111-4111-8111-111111111111"
	const stock = "22222222-2222-4222-8222-222222222222"
	raw := `{"action":"receive","kind":"mass","requestId":"` + request + `","stockId":"` + stock + `","quantity":10,"reference":"r"}`
	c, ok := parseMeasuredCommand([]byte(raw))
	if !ok {
		t.Fatal("invalid fixture")
	}
	receipt := `{"requestId":"` + request + `","stockId":"` + stock + `","storeId":1,"itemId":2,"quantity":10,"reference":"r","unit":"غ","availableBefore":5,"availableAfter":15}`
	if !json.Valid([]byte(receipt)) || !validMeasuredReceipt([]byte(receipt), c, 1, 2) {
		t.Fatal("rejected valid receipt")
	}
	for _, bad := range []string{strings.Replace(receipt, `"itemId":2`, `"itemId":3`, 1),
		strings.Replace(receipt, `"availableAfter":15`, `"availableAfter":16`, 1),
		strings.Replace(receipt, `"unit":"غ"`, `"unit":"مل"`, 1),
		strings.Replace(receipt, `"reference":"r"`, `"reference":"other"`, 1)} {
		if validMeasuredReceipt([]byte(bad), c, 1, 2) {
			t.Fatalf("accepted mismatched receipt %s", bad)
		}
	}
}
