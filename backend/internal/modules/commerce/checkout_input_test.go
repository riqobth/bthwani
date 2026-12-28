package commerce

import (
	"bytes"
	"encoding/json"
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
