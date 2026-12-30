package commerce

import (
	"fmt"
	"strings"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestReviewedOrderRejectsChangedPayableTotal(t *testing.T) {
	total := int64(175)
	code := "SAVE"
	input := httpapi.CreateOrderInput{StoreId: 1, ExpectedTotalMinor: total, CouponCode: &code,
		Items: []httpapi.OrderItemInput{{ItemId: 2, Quantity: 2, Expected: httpapi.ExpectedOffer{Title: "Item", Unit: "unit", Currency: "USD", PriceMinor: 100}}}}
	order := httpapi.Order{StoreId: 1, Currency: "USD", TotalMinor: 175, AppliedCoupon: &httpapi.AppliedOrderCoupon{Code: code},
		Items: []httpapi.OrderLineItem{{ItemId: 2, Quantity: 2, Title: "Item", Unit: "unit", UnitPriceMinor: 100, LineTotalMinor: 200}}}
	if !matchesOffers(input, order) {
		t.Fatal("unchanged reviewed order rejected")
	}
	order.TotalMinor = 180
	if matchesOffers(input, order) {
		t.Fatal("changed discount accepted")
	}
	order.TotalMinor = 175
	order.Items[0].Quantity = 1
	if matchesOffers(input, order) {
		t.Fatal("changed quantity accepted")
	}
	order.Items[0].Quantity = 2
	order.StoreId = 3
	if matchesOffers(input, order) {
		t.Fatal("changed store accepted")
	}
}

func TestReviewedOrderRejectsChangedCatalogueIdentity(t *testing.T) {
	version := strings.Repeat("a", 64)
	changed := strings.Repeat("b", 64)
	input := httpapi.CreateOrderInput{StoreId: 1, ExpectedTotalMinor: 100,
		Items: []httpapi.OrderItemInput{{ItemId: 2, Quantity: 1, Expected: httpapi.ExpectedOffer{
			Title: "Item", Unit: "unit", Currency: "USD", PriceMinor: 100, CatalogIdentityVersion: &version}}}}
	order := httpapi.Order{StoreId: 1, Currency: "USD", TotalMinor: 100,
		Items: []httpapi.OrderLineItem{{ItemId: 2, Quantity: 1, Title: "Item", Unit: "unit", UnitPriceMinor: 100, CatalogIdentityVersion: &version}}}
	if !matchesOffers(input, order) {
		t.Fatal("matching identity rejected")
	}
	order.Items[0].CatalogIdentityVersion = &changed
	if matchesOffers(input, order) {
		t.Fatal("changed identity accepted")
	}
	order.Items[0].CatalogIdentityVersion = nil
	if matchesOffers(input, order) {
		t.Fatal("missing identity accepted")
	}
}

func TestCouponRequiresReviewedTotal(t *testing.T) {
	body := `{"requestId":"00000000-0000-4000-8000-000000000001","storeId":1,"couponCode":"SAVE","items":[{"itemId":2,"quantity":2,"expected":{"title":"Item","unit":"unit","currency":"USD","priceMinor":100}}]}`
	if _, _, _, ok := decodeCreateOrder(strings.NewReader(body)); ok {
		t.Fatal("coupon without reviewed total accepted")
	}
	body = strings.Replace(body, `"couponCode"`, `"expectedTotalMinor":175,"couponCode"`, 1)
	if input, _, _, ok := decodeCreateOrder(strings.NewReader(body)); !ok || input.ExpectedTotalMinor != 175 {
		t.Fatal("reviewed coupon total rejected")
	}
}

func TestCheckoutRequiresReviewedTerms(t *testing.T) {
	base := `{"requestId":"00000000-0000-4000-8000-000000000001","storeId":1,"expectedTotalMinor":200,"items":[{"itemId":2,"quantity":2,"expected":{"title":"Item","unit":"unit","currency":"USD","priceMinor":100}}]}`
	input, _, _, ok := decodeCreateOrder(strings.NewReader(base))
	if !ok || !validReviewedCheckout(input) {
		t.Fatal("reviewed checkout rejected")
	}
	for _, body := range []string{
		strings.Replace(base, `"expectedTotalMinor":200,`, "", 1),
		strings.Replace(base, `,"expected":{"title":"Item","unit":"unit","currency":"USD","priceMinor":100}`, "", 1),
		strings.Replace(base, `"expectedTotalMinor":200`, `"expectedTotalMinor":null`, 1),
	} {
		if _, _, _, ok := decodeCreateOrder(strings.NewReader(body)); ok {
			t.Fatal("unreviewed checkout accepted")
		}
	}
	input.ExpectedTotalMinor = 199
	if validReviewedCheckout(input) {
		t.Fatal("changed total accepted")
	}
}

func TestReviewedCheckoutPreservesDraftToken(t *testing.T) {
	base := `{"requestId":"00000000-0000-4000-8000-000000000001","draftToken":"00000000-0000-4000-8000-000000000002","storeId":1,"expectedTotalMinor":200,"items":[{"itemId":2,"quantity":2,"expected":{"title":"Item","unit":"unit","currency":"USD","priceMinor":100}}]}`
	input, _, _, ok := decodeCreateOrder(strings.NewReader(base))
	if !ok || input.DraftToken == nil || input.DraftToken.String() != "00000000-0000-4000-8000-000000000002" {
		t.Fatal("draft token was not preserved")
	}
	for _, token := range []string{`"invalid"`, `"00000000-0000-0000-0000-000000000000"`, "null"} {
		body := strings.Replace(base, `"00000000-0000-4000-8000-000000000002"`, token, 1)
		if _, _, _, ok := decodeCreateOrder(strings.NewReader(body)); ok {
			t.Fatal("invalid draft token accepted")
		}
	}
}

func TestReviewedCheckoutUsesDiscountedPayableForDeliveryAndMixedTender(t *testing.T) {
	code := "SAVE"
	delivery := httpapi.HandoverMethodDelivery
	wallet := int64(175)
	input := httpapi.CreateOrderInput{
		ExpectedTotalMinor: 175, CouponCode: &code, HandoverMethod: &delivery, WalletMinor: &wallet,
		Items: []httpapi.OrderItemInput{{ItemId: 2, Quantity: 2,
			Expected: httpapi.ExpectedOffer{PriceMinor: 100, Currency: "USD"}}},
	}
	if validReviewedCheckout(input) {
		t.Fatal("mixed tender without a cash share accepted")
	}
	wallet = 174
	if !validReviewedCheckout(input) {
		t.Fatal("positive discounted cash share rejected")
	}
	input.WalletMinor = nil
	input.ExpectedTotalMinor = 0
	if validReviewedCheckout(input) {
		t.Fatal("zero payable delivery accepted")
	}
}

func TestStorePoliciesRequireExactPublishedRevisions(t *testing.T) {
	pages := []httpapi.StorePage{
		{Kind: httpapi.Returns, Revision: 3},
		{Kind: httpapi.Warranty, Revision: 1},
	}
	expected := httpapi.StorePolicyRevisions{Returns: 3, Warranty: 1}
	if !matchesStorePolicies(&expected, &pages) || matchesStorePolicies(nil, &pages) {
		t.Fatal("published policies must be reviewed")
	}
	changed := expected
	changed.Warranty++
	if matchesStorePolicies(&changed, &pages) || matchesStorePolicies(&expected, nil) {
		t.Fatal("changed or unavailable historical policies accepted")
	}
	empty := []httpapi.StorePage{}
	if !matchesStorePolicies(nil, &empty) || !matchesStorePolicies(nil, nil) {
		t.Fatal("legacy checkout without published policies rejected")
	}
}

func TestDecodeStorePolicyRevisions(t *testing.T) {
	base := `{"requestId":"00000000-0000-4000-8000-000000000001","storeId":1,"expectedTotalMinor":200,"items":[{"itemId":2,"quantity":2,"expected":{"title":"Item","unit":"unit","currency":"USD","priceMinor":100}}]`
	for _, value := range []string{
		`{"returns":1,"warranty":0,"privacy":0,"terms":2}`,
		`{"returns":0,"warranty":0,"privacy":0,"terms":0}`,
	} {
		input, _, _, ok := decodeCreateOrder(strings.NewReader(base + `,"storePolicyRevisions":` + value + `}`))
		if !ok || input.StorePolicyRevisions == nil {
			t.Fatalf("valid revisions rejected: %s", value)
		}
	}
	for _, value := range []string{
		`null`, `{}`, `{"returns":1,"warranty":0,"privacy":0,"terms":-1}`,
		`{"returns":1,"warranty":0,"privacy":0,"terms":1.1}`,
		`{"returns":1,"warranty":0,"privacy":0,"terms":0,"extra":0}`,
	} {
		if _, _, _, ok := decodeCreateOrder(strings.NewReader(base + `,"storePolicyRevisions":` + value + `}`)); ok {
			t.Fatalf("invalid revisions accepted: %s", value)
		}
	}
}

func TestGiftCheckoutAndReplay(t *testing.T) {
	base := `{"requestId":"00000000-0000-4000-8000-000000000001","storeId":1,"expectedTotalMinor":100,"items":[{"itemId":2,"quantity":1,"expected":{"title":"Item","unit":"unit","currency":"USD","priceMinor":100}}],"gift":%s}`
	for _, gift := range []string{`{}`, `{"message":"كل عام وأنت بخير"}`} {
		if parsed, _, _, ok := decodeCreateOrder(strings.NewReader(fmt.Sprintf(base, gift))); !ok || parsed.Gift == nil {
			t.Fatalf("valid gift rejected or discarded: %s", gift)
		}
	}
	for _, gift := range []string{`null`, `{"message":""}`, `{"message":" leading"}`, `{"message":"a\nb"}`, `{"other":true}`, `{"message":"a","other":true}`} {
		if _, _, _, ok := decodeCreateOrder(strings.NewReader(fmt.Sprintf(base, gift))); ok {
			t.Fatalf("invalid gift accepted: %s", gift)
		}
	}
	message := "Happy birthday"
	input := httpapi.CreateOrderInput{StoreId: 1, ExpectedTotalMinor: 100, Gift: &httpapi.OrderGift{Message: &message},
		Items: []httpapi.OrderItemInput{{ItemId: 2, Quantity: 1, Expected: httpapi.ExpectedOffer{Title: "Item", Unit: "unit", Currency: "USD", PriceMinor: 100}}}}
	order := httpapi.Order{StoreId: 1, Currency: "USD", TotalMinor: 100, Gift: &httpapi.OrderGift{Message: &message},
		Items: []httpapi.OrderLineItem{{ItemId: 2, Quantity: 1, Title: "Item", Unit: "unit", UnitPriceMinor: 100, LineTotalMinor: 100}}}
	if !matchesOffers(input, order) {
		t.Fatal("matching gift rejected")
	}
	order.Gift = nil
	if matchesOffers(input, order) {
		t.Fatal("missing gift accepted")
	}
	order.Gift = &httpapi.OrderGift{}
	if matchesOffers(input, order) {
		t.Fatal("removed message accepted")
	}
}

func TestAutomaticDiscountRequiresExactReview(t *testing.T) {
	base := `{"requestId":"00000000-0000-4000-8000-000000000001","storeId":1,"expectedTotalMinor":140,"automaticDiscountReview":{"campaignId":7,"code":"AUTO60","discountMinor":60},"items":[{"itemId":2,"quantity":2,"expected":{"title":"Item","unit":"unit","currency":"USD","priceMinor":100}}]}`
	input, _, _, ok := decodeCreateOrder(strings.NewReader(base))
	if !ok || !validReviewedCheckout(input) || input.AutomaticDiscountReview == nil {
		t.Fatal("valid automatic review rejected")
	}
	for _, body := range []string{
		strings.Replace(base, `"discountMinor":60`, `"discountMinor":0`, 1),
		strings.Replace(base, `"code":"AUTO60"`, `"code":"auto60"`, 1),
		strings.Replace(base, `"storeId":1`, `"storeId":1,"couponCode":"PRIVATE"`, 1),
		strings.Replace(base, `"campaignId":7,`, "", 1),
	} {
		if _, _, _, valid := decodeCreateOrder(strings.NewReader(body)); valid {
			t.Fatal("invalid automatic review accepted")
		}
	}
	input.ExpectedTotalMinor = 141
	if validReviewedCheckout(input) {
		t.Fatal("changed discount total accepted")
	}
	input.ExpectedTotalMinor = 140
	order := httpapi.Order{StoreId: 1, Currency: "USD", TotalMinor: 140,
		AppliedCoupon: &httpapi.AppliedOrderCoupon{Code: "AUTO60", DiscountMinor: 60},
		Items:         []httpapi.OrderLineItem{{ItemId: 2, Quantity: 2, Title: "Item", Unit: "unit", UnitPriceMinor: 100, LineTotalMinor: 200}}}
	if !matchesOffers(input, order) {
		t.Fatal("matching automatic discount rejected")
	}
	order.AppliedCoupon.DiscountMinor = 59
	if matchesOffers(input, order) {
		t.Fatal("changed automatic discount accepted")
	}
}
