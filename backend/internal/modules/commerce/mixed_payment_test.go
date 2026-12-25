package commerce

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const mixedCheckout = `{"requestId":"11111111-1111-4111-8111-111111111112","storeId":1,"handoverMethod":"delivery","deliverySource":"bthwani","deliveryDestination":{"serviceAreaId":3,"address":"شارع الزبيري","recipientName":"منى"},"paymentMode":"mixed","walletMinor":300,"riskConfirmed":true,"items":[{"itemId":2,"quantity":1,"expected":{"title":"خبز","unit":"piece","currency":"YER","priceMinor":500}}]}`

func TestMixedCheckoutRequiresExactReviewedShares(t *testing.T) {
	input, _, _, ok := decodeCreateOrder(strings.NewReader(mixedCheckout))
	if !ok || !validReviewedCheckout(input) || input.WalletMinor == nil || *input.WalletMinor != 300 {
		t.Fatal("valid mixed checkout rejected")
	}
	for _, replacement := range []string{
		`"walletMinor":0,`, `"walletMinor":-1,`, `"walletMinor":1.5,`,
		`"walletMinor":"300",`, `"walletMinor":9007199254740992,`, ``,
	} {
		raw := strings.Replace(mixedCheckout, `"walletMinor":300,`, replacement, 1)
		if _, _, _, ok := decodeCreateOrder(strings.NewReader(raw)); ok {
			t.Fatalf("invalid wallet share accepted: %q", replacement)
		}
	}
	for _, raw := range []string{
		strings.Replace(mixedCheckout, `"paymentMode":"mixed"`, `"paymentMode":"cash"`, 1),
		strings.Replace(mixedCheckout, `"deliverySource":"bthwani"`, `"deliverySource":"store"`, 1),
		strings.Replace(mixedCheckout, `"handoverMethod":"delivery"`, `"handoverMethod":"pickup"`, 1),
		strings.Replace(mixedCheckout, `"riskConfirmed":true`, `"riskConfirmed":"true"`, 1),
		strings.Replace(mixedCheckout, `,"expected":{"title":"خبز","unit":"piece","currency":"YER","priceMinor":500}`, "", 1),
	} {
		if _, _, _, ok := decodeCreateOrder(strings.NewReader(raw)); ok {
			t.Fatal("invalid mixed checkout accepted")
		}
	}
	for _, amount := range []int64{500, 501} {
		input.WalletMinor = &amount
		if validReviewedCheckout(input) {
			t.Fatal("nonpositive cash remainder accepted")
		}
	}
}

func TestMixedReadbackRequiresNegotiationAndValidEvidence(t *testing.T) {
	request := httptest.NewRequest(http.MethodPost, "/orders", nil)
	if mixedTenderRequested(request) {
		t.Fatal("legacy client opted in")
	}
	request.Header.Add("X-BTHWANI-Mixed-Tender", "v1")
	if !mixedTenderRequested(request) {
		t.Fatal("valid opt-in rejected")
	}
	request.Header.Add("X-BTHWANI-Mixed-Tender", "v1")
	if mixedTenderRequested(request) {
		t.Fatal("ambiguous opt-in accepted")
	}
	method, source := httpapi.HandoverMethodDelivery, httpapi.DeliverySourceBthwani
	order := httpapi.Order{Currency: "YER", TotalMinor: 500, HandoverMethod: &method, DeliverySource: &source}
	valid := []byte(`{"walletMinor":300,"cashMinor":200,"currency":"YER","state":"wallet_held"}`)
	if err := attachPaymentSplit(&order, valid); err != nil || order.PaymentSplit == nil {
		t.Fatal("valid split rejected", err)
	}
	for _, raw := range []string{
		`{"walletMinor":300,"cashMinor":199,"currency":"YER","state":"wallet_held"}`,
		`{"walletMinor":300,"cashMinor":200,"currency":"USD","state":"wallet_held"}`,
		`{"walletMinor":0,"cashMinor":500,"currency":"YER","state":"wallet_held"}`,
		`{"walletMinor":300,"cashMinor":200,"currency":"YER","state":"unknown"}`,
		`{"walletMinor":300,"cashMinor":200,"currency":"YER","state":"wallet_held","extra":true}`,
		string(valid) + `{}`,
	} {
		if err := attachPaymentSplit(&order, []byte(raw)); err == nil {
			t.Fatalf("invalid split accepted: %s", raw)
		}
	}
	order.DeliverySource = nil
	if attachPaymentSplit(&order, valid) == nil {
		t.Fatal("split accepted without platform delivery")
	}
}
