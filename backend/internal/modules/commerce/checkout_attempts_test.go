package commerce

import (
	"bytes"
	"strings"
	"testing"
)

func TestReviewedCheckoutAttemptCanonicalBody(t *testing.T) {
	const raw = `{"requestId":"11111111-1111-4111-8111-111111111111","storeId":1,"items":[{"itemId":2,"quantity":1,"expected":{"title":"B","unit":"kg","currency":"YER","priceMinor":0}},{"itemId":1,"quantity":2,"expected":{"title":"A","unit":"kg","currency":"YER","priceMinor":3}}]}`
	body, _, _, ok := decodeCreateOrder(strings.NewReader(raw))
	if !ok || !validReviewedCheckout(body) {
		t.Fatal("valid reviewed attempt rejected")
	}
	a, err := checkoutBody(body)
	if err != nil {
		t.Fatal(err)
	}
	body.Items[0], body.Items[1] = body.Items[1], body.Items[0]
	b, err := checkoutBody(body)
	if err != nil || !bytes.Equal(a, b) {
		t.Fatal("order of reviewed lines changed identity", err)
	}
	body.Items[0].Expected.Currency = "USD"
	if validReviewedCheckout(body) {
		t.Fatal("mixed currency accepted")
	}
	body.Items[0].Expected.Currency = "YER"
	body.Items[0].Expected.PriceMinor = 9007199254740991
	if validReviewedCheckout(body) {
		t.Fatal("unsafe total accepted")
	}
	body.Items[0].Expected = nil
	if validReviewedCheckout(body) {
		t.Fatal("unreviewed attempt accepted")
	}
	body.Items = nil
	if validReviewedCheckout(body) {
		t.Fatal("empty attempt accepted")
	}
}
