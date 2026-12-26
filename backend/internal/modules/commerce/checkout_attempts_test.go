package commerce

import (
	"bytes"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestCampaignSourceReviewedAndNegotiated(t *testing.T) {
	const base = `{"requestId":"11111111-1111-4111-8111-111111111111","storeId":1,"campaignId":42,"items":[{"itemId":2,"quantity":1,"expected":{"title":"B","unit":"kg","currency":"YER","priceMinor":100}}]}`
	input, _, _, ok := decodeCreateOrder(strings.NewReader(base))
	if !ok || input.CampaignId == nil || *input.CampaignId != 42 {
		t.Fatal("campaign source was not preserved")
	}
	raw, err := checkoutBody(input)
	if err != nil || !bytes.Contains(raw, []byte(`"campaignId":42`)) {
		t.Fatal("campaign source missing from reviewed intent", err)
	}
	for _, value := range []string{"0", "-1", "1.5", `"42"`, "null", "9007199254740992"} {
		if _, _, _, ok := decodeCreateOrder(strings.NewReader(strings.Replace(base, "42", value, 1))); ok {
			t.Fatalf("invalid source accepted %s", value)
		}
	}
	for _, header := range []string{"", "v2", "v1"} {
		request := httptest.NewRequest("GET", "/orders/checkout-attempt", nil)
		if header != "" {
			request.Header.Set("X-BTHWANI-Campaign-Source", header)
		}
		response := httptest.NewRecorder()
		if allowed := allowPinnedCheckout(response, request, raw); allowed != (header == "v1") {
			t.Fatalf("unexpected source negotiation for %q", header)
		}
	}
}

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

	const deliveryRaw = `{"requestId":"11111111-1111-4111-8111-111111111112","storeId":1,"handoverMethod":"delivery","deliverySource":"store","deliveryDestination":{"serviceAreaId":3,"address":"شارع الزبيري","recipientName":"منى"},"items":[{"itemId":2,"quantity":1,"expected":{"title":"B","unit":"kg","currency":"YER","priceMinor":100}}]}`
	delBody, _, _, ok := decodeCreateOrder(strings.NewReader(deliveryRaw))
	if !ok || !validReviewedCheckout(delBody) || delBody.DeliveryDestination == nil || delBody.DeliveryDestination.ServiceAreaId != 3 {
		t.Fatal("valid reviewed delivery attempt rejected")
	}
}

func TestCashConfirmationReviewedIdentity(t *testing.T) {
	const raw = `{"requestId":"11111111-1111-4111-8111-111111111112","storeId":1,"handoverMethod":"delivery","deliverySource":"bthwani","deliveryDestination":{"serviceAreaId":3,"address":"شارع الزبيري","recipientName":"منى"},"paymentMode":"cash","riskConfirmed":true,"items":[{"itemId":2,"quantity":1,"expected":{"title":"B","unit":"kg","currency":"YER","priceMinor":100}}]}`
	input, _, _, ok := decodeCreateOrder(strings.NewReader(raw))
	if !ok || input.RiskConfirmed == nil || !*input.RiskConfirmed {
		t.Fatal("cash confirmation rejected")
	}
	withoutExpected := strings.Replace(raw, `,"expected":{"title":"B","unit":"kg","currency":"YER","priceMinor":100}`, "", 1)
	if _, _, _, ok := decodeCreateOrder(strings.NewReader(withoutExpected)); ok {
		t.Fatal("confirmation without reviewed price accepted")
	}
	confirmed, err := checkoutBody(input)
	if err != nil {
		t.Fatal(err)
	}
	input.RiskConfirmed = nil
	unconfirmed, err := checkoutBody(input)
	if err != nil || bytes.Equal(confirmed, unconfirmed) {
		t.Fatal("confirmation lost from reviewed intent")
	}
	for _, invalid := range []string{
		strings.Replace(raw, `"riskConfirmed":true`, `"riskConfirmed":"true"`, 1),
		strings.Replace(raw, `"paymentMode":"cash"`, `"paymentMode":"wallet"`, 1),
	} {
		if _, _, _, ok := decodeCreateOrder(strings.NewReader(invalid)); ok {
			t.Fatal("invalid confirmation accepted")
		}
	}
}
