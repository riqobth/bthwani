package commerce

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestCheckoutBodyDoesNotReorderReviewedInput(t *testing.T) {
	input := httpapi.CreateOrderInput{Items: []httpapi.OrderItemInput{{ItemId: 8}, {ItemId: 2}}}
	first, err := checkoutBody(input)
	if err != nil {
		t.Fatal(err)
	}
	if input.Items[0].ItemId != 8 || input.Items[1].ItemId != 2 {
		t.Fatal("canonicalization changed the caller's item order")
	}
	input.Items[0], input.Items[1] = input.Items[1], input.Items[0]
	second, err := checkoutBody(input)
	if err != nil || !bytes.Equal(first, second) {
		t.Fatal("equivalent item ordering changed the reviewed command")
	}
	var canonical httpapi.CreateOrderInput
	if err := json.Unmarshal(first, &canonical); err != nil || canonical.Items[0].ItemId != 2 {
		t.Fatal("reviewed command was not ordered by item ID")
	}
}

func TestReviewedCheckoutRequiresNegotiatedCapabilities(t *testing.T) {
	const base = `{"requestId":"00000000-0000-4000-8000-000000000001","storeId":1,"expectedTotalMinor":200,"items":[{"itemId":2,"quantity":2,"expected":{"title":"Item","unit":"unit","currency":"USD","priceMinor":100}}]}`
	body := strings.Replace(base, `"storeId":1`, `"storeId":1,"campaignId":7`, 1)
	for _, tc := range []struct {
		name, capability string
		valid            bool
	}{{"missing", "", false}, {"invalid", "v2", false}, {"supported", "v1", true}} {
		t.Run(tc.name, func(t *testing.T) {
			req := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(body))
			req.Header.Set("Content-Type", "application/json")
			if tc.capability != "" {
				req.Header.Set("X-BTHWANI-Campaign-Source", tc.capability)
			}
			_, _, _, ok := decodeReviewedCheckout(req)
			if ok != tc.valid {
				t.Fatalf("accepted %v, want %v", ok, tc.valid)
			}
		})
	}
}
