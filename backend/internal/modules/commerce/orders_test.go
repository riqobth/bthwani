package commerce

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDecodeCreateOrder(t *testing.T) {
	valid := `{"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed","storeId":10,"items":[{"itemId":1,"quantity":2},{"itemId":2,"quantity":3}]}`
	got, ids, qtys, ok := decodeCreateOrder(strings.NewReader(valid))
	if !ok || got.StoreId != 10 || len(ids) != 2 || ids[0] != 1 || qtys[1] != 3 || got.HandoverMethod != nil || got.DeliveryDestination != nil {
		t.Fatalf("valid create order rejected: (%+v, %v, %v, %v)", got, ids, qtys, ok)
	}

	validPickup := `{"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed","storeId":10,"handoverMethod":"pickup","items":[{"itemId":1,"quantity":1}]}`
	got, _, _, ok = decodeCreateOrder(strings.NewReader(validPickup))
	if !ok || got.HandoverMethod == nil || *got.HandoverMethod != httpapi.HandoverMethodPickup || got.DeliveryDestination != nil {
		t.Fatalf("valid pickup order rejected: (%+v, %v)", got, ok)
	}

	validDelivery := `{"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed","storeId":10,"handoverMethod":"delivery","deliverySource":"bthwani","deliveryDestination":{"serviceAreaId":5,"address":"شارع حدة مبنى 4","recipientName":"سعيد علي"},"items":[{"itemId":1,"quantity":1}]}`
	got, _, _, ok = decodeCreateOrder(strings.NewReader(validDelivery))
	if !ok || got.HandoverMethod == nil || *got.HandoverMethod != httpapi.HandoverMethodDelivery || got.DeliverySource == nil || *got.DeliverySource != httpapi.DeliverySourceBthwani || got.DeliveryDestination == nil || got.DeliveryDestination.ServiceAreaId != 5 || got.DeliveryDestination.Address != "شارع حدة مبنى 4" || got.DeliveryDestination.RecipientName != "سعيد علي" {
		t.Fatalf("valid delivery order rejected: (%+v, %v)", got, ok)
	}
	legacyDelivery := strings.Replace(validDelivery, `,"deliverySource":"bthwani"`, ``, 1)
	if got, _, _, ok = decodeCreateOrder(strings.NewReader(legacyDelivery)); !ok || got.DeliverySource != nil {
		t.Fatalf("legacy delivery without a source must retain the Store Captain default: (%+v, %v)", got, ok)
	}
	cashDelivery := strings.Replace(validDelivery, `"items":`, `"paymentMode":"cash","items":`, 1)
	if got, _, _, ok = decodeCreateOrder(strings.NewReader(cashDelivery)); !ok || got.PaymentMode == nil || string(*got.PaymentMode) != "cash" {
		t.Fatalf("valid platform cash delivery rejected: (%+v, %v)", got, ok)
	}

	invalid := []string{
		strings.Replace(cashDelivery, `"bthwani"`, `"store"`, 1),
		strings.Replace(cashDelivery, `"cash"`, `"unknown"`, 1),
		strings.Replace(cashDelivery, `"cash"`, `42`, 1),
		strings.Replace(validPickup, `"items":`, `"paymentMode":"cash","items":`, 1),
		`{}`,
		valid + `{}`,
		strings.Replace(valid, `"items":`, `"extra":1,"items":`, 1),
		strings.Replace(valid, `"storeId":10`, `"storeId":0`, 1),
		strings.Replace(valid, `"storeId":10`, `"storeId":10.5`, 1),
		strings.Replace(valid, `"items":[{"itemId":1,"quantity":2},{"itemId":2,"quantity":3}]`, `"items":[]`, 1),
		strings.Replace(valid, `"itemId":2`, `"itemId":1`, 1),
		strings.Replace(valid, `"quantity":2`, `"quantity":0`, 1),
		strings.Replace(valid, `"quantity":2`, `"quantity":-1`, 1),
		strings.Replace(valid, `"quantity":2`, `"quantity":1.5`, 1),
		strings.Replace(valid, `"quantity":2`, `"quantity":10001`, 1),
		strings.Replace(valid, `"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed"`, `"requestId":"bad"`, 1),
		strings.Replace(validPickup, `"pickup"`, `"courier"`, 1),
		strings.Replace(validPickup, `"pickup"`, `"delivery"`, 1),
		strings.Replace(validDelivery, `"delivery"`, `"pickup"`, 1),
		strings.Replace(validDelivery, `"deliverySource":"bthwani"`, `"deliverySource":"unknown"`, 1),
		strings.Replace(validPickup, `"handoverMethod":"pickup"`, `"handoverMethod":"pickup","deliverySource":"store"`, 1),
		strings.Replace(validDelivery, `"serviceAreaId":5`, `"serviceAreaId":0`, 1),
		strings.Replace(validDelivery, `"شارع حدة مبنى 4"`, `" شارع حدة"`, 1),
		strings.Replace(validDelivery, `"سعيد علي"`, `"سعيد\nعلي"`, 1),
		strings.Replace(validDelivery, `"سعيد علي"`, `""`, 1),
		strings.Replace(validDelivery, `"recipientName":"سعيد علي"`, `"recipientName":"سعيد علي","extra":1`, 1),
	}
	for _, raw := range invalid {
		if _, _, _, ok := decodeCreateOrder(strings.NewReader(raw)); ok {
			t.Errorf("invalid create order accepted: %s", raw)
		}
	}
}

func TestDecodeOrderCancelAndTransition(t *testing.T) {
	if rev, ok := decodeOrderCancel(strings.NewReader(`{"revision":"1"}`)); !ok || rev != 1 {
		t.Fatal("valid cancel payload rejected")
	}
	for _, raw := range []string{`{}`, `{"revision":"0"}`, `{"revision":"01"}`, `{"revision":"1","extra":"x"}`} {
		if _, ok := decodeOrderCancel(strings.NewReader(raw)); ok {
			t.Errorf("invalid cancel accepted: %s", raw)
		}
	}

	for _, action := range []string{"accept", "reject", "mark_ready", "complete", "authorize", "reoffer"} {
		raw := `{"action":"` + action + `","revision":"2"}`
		got, rev, ok := decodeOrderTransition(strings.NewReader(raw))
		if !ok || string(got) != action || rev != 2 {
			t.Fatalf("valid transition rejected: %s", raw)
		}
	}
	for _, raw := range []string{`{"action":"cancel","revision":"1"}`, `{"action":"accept","revision":"01"}`, `{"action":"accept","revision":"1","extra":"x"}`} {
		if _, _, ok := decodeOrderTransition(strings.NewReader(raw)); ok {
			t.Errorf("invalid transition accepted: %s", raw)
		}
	}
}

func TestDeliveryAndStoreActionsRemainDistinct(t *testing.T) {
	for _, action := range []string{"request", "withdraw", "claim", "pickup", "receive"} {
		raw := `{"action":"` + action + `","revision":"3"}`
		got, rev, ok := httpapi.DecodeRevisionAction[httpapi.DeliveryInputAction](strings.NewReader(raw))
		if !ok || string(got) != action || rev != 3 {
			t.Errorf("invalid decoding for %s", action)
		}
		if _, _, ok := decodeOrderTransition(strings.NewReader(raw)); ok {
			t.Errorf("delivery action accepted on Store route: %s", action)
		}
	}
	for _, raw := range []string{`{"action":"authorize","revision":"3"}`, `{"action":"claim","revision":"03"}`, `{"action":"claim","revision":"3","captainId":"7"}`} {
		if _, _, ok := httpapi.DecodeRevisionAction[httpapi.DeliveryInputAction](strings.NewReader(raw)); ok {
			t.Errorf("accepted %s", raw)
		}
	}
}

func TestReviewedZeroOfferPrice(t *testing.T) {
	raw := `{"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed","storeId":1,"items":[{"itemId":1,"quantity":2,"expected":{"title":"Free","unit":"piece","currency":"YER","priceMinor":0}},{"itemId":2,"quantity":1,"expected":{"title":"Paid","unit":"piece","currency":"YER","priceMinor":100}}]}`
	got, _, _, ok := decodeCreateOrder(strings.NewReader(raw))
	if !ok || got.Items[0].Expected.PriceMinor != 0 || got.Items[1].Expected.PriceMinor != 100 {
		t.Fatal("reviewed mixed order rejected")
	}
	for _, invalid := range []string{strings.Replace(raw, `"priceMinor":0`, `"priceMinor":null`, 1), strings.Replace(raw, `"priceMinor":0`, `"priceMinor":-1`, 1), strings.Replace(raw, `,"priceMinor":0`, "", 1)} {
		if _, _, _, ok := decodeCreateOrder(strings.NewReader(invalid)); ok {
			t.Fatal("missing or invalid quote price accepted")
		}
	}
}

func TestOneOrderRequiresAnUnambiguousProjection(t *testing.T) {
	row := httpapi.Order{Id: 31}
	cause := errors.New("database read interrupted")
	for _, tc := range []struct {
		name    string
		rows    []httpapi.Order
		failure error
		want    error
	}{
		{"missing", nil, nil, pgx.ErrNoRows},
		{"query failure", nil, cause, cause},
		{"multiple rows", []httpapi.Order{row, {Id: 32}}, nil, nil},
		{"single row", []httpapi.Order{row}, nil, nil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, err := oneOrder(tc.rows, tc.failure)
			if tc.name == "multiple rows" {
				if err == nil || got.Id != 0 {
					t.Fatalf("ambiguous projection accepted: %+v, %v", got, err)
				}
				return
			}
			if !errors.Is(err, tc.want) {
				t.Fatalf("error = %v, want %v", err, tc.want)
			}
			if tc.want == nil && got.Id != row.Id {
				t.Fatalf("order = %+v, want %d", got, row.Id)
			}
		})
	}
}

type failedOrderProjection struct {
	commercequeries.DBTX
	err error
}

func (p failedOrderProjection) Query(context.Context, string, ...any) (pgx.Rows, error) {
	if p.err != nil {
		return nil, p.err
	}
	return &invalidOrderRows{}, nil
}

type invalidOrderRows struct {
	pgx.Rows
	at int
}

func (r *invalidOrderRows) Next() bool { r.at++; return r.at <= 2 }
func (*invalidOrderRows) Close()       {}
func (*invalidOrderRows) Err() error   { return nil }
func (r *invalidOrderRows) Scan(dest ...any) error {
	items := dest[len(dest)-1].(*[]byte)
	*items = []byte("[]")
	if r.at == 2 {
		*items = []byte("]")
	}
	return nil
}

func TestOrderListsRefuseIncompleteDatabaseRead(t *testing.T) {
	subject := uuid.MustParse("a1111111-1111-4111-8111-111111111111")
	for _, tc := range []struct {
		name string
		err  error
	}{
		{"connection unavailable", errors.New("database read interrupted")},
		{"invalid second row", nil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			api := Commerce{
				queries:              commercequeries.New(failedOrderProjection{err: tc.err}),
				requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return subject, true },
				ownsStore:            func(context.Context, uuid.UUID, int64) (bool, error) { return true, nil },
			}
			for _, scope := range []string{"customer", "merchant"} {
				w := httptest.NewRecorder()
				req := httptest.NewRequest(http.MethodGet, "/", nil)
				if scope == "customer" {
					api.ListCustomerOrders(w, req)
				} else {
					api.ListStoreOrders(w, req, 31, httpapi.ListStoreOrdersParams{})
				}
				if w.Code != http.StatusServiceUnavailable || strings.Contains(w.Body.String(), "items") {
					t.Fatalf("%s returned incomplete order data: %d %s", scope, w.Code, w.Body.String())
				}
			}
		})
	}
}

func TestPickupSelectionMustMatchCommittedLocation(t *testing.T) {
	raw := `{"requestId":"21e00000-0000-4000-8000-000000000001","storeId":7,"handoverMethod":"pickup","pickupSelection":{"branchId":"21e00000-0000-4000-8000-000000000002","revision":"3"},"items":[{"itemId":8,"quantity":1}]}`
	input, _, _, ok := decodeCreateOrder(strings.NewReader(raw))
	if !ok || input.PickupSelection == nil || input.PickupSelection.Revision != "3" {
		t.Fatal("reviewed branch missing")
	}
	for _, invalid := range []string{
		strings.Replace(raw, `"revision":"3"`, `"revision":"0"`, 1),
		strings.Replace(raw, `"revision":"3"`, `"revision":"9223372036854775808"`, 1),
		strings.Replace(raw, `"pickup"`, `"delivery"`, 1),
		strings.Replace(raw, `"revision":"3"`, `"revision":"3","address":"untrusted"`, 1),
	} {
		if _, _, _, ok := decodeCreateOrder(strings.NewReader(invalid)); ok {
			t.Fatal("accepted invalid pickup selection")
		}
	}
	location := &httpapi.PickupLocation{BranchId: input.PickupSelection.BranchId, Revision: "3"}
	order := httpapi.Order{HandoverMethod: input.HandoverMethod, PickupLocation: location}
	if !matchesOffers(input, order) {
		t.Fatal("matching historical branch was rejected")
	}
	location.Revision = "4"
	if matchesOffers(input, order) {
		t.Fatal("checkout replay accepted a different branch revision")
	}
	location.Revision = "3"
	input.PickupSelection = nil
	if matchesOffers(input, order) {
		t.Fatal("checkout replay silently dropped the pickup branch")
	}
}

func TestCouponCodeMustMatchAppliedCoupon(t *testing.T) {
	raw := `{"requestId":"21e00000-0000-4000-8000-000000000001","storeId":7,"couponCode":"save10","items":[{"itemId":8,"quantity":1}]}`
	input, _, _, ok := decodeCreateOrder(strings.NewReader(raw))
	if !ok || input.CouponCode == nil || *input.CouponCode != "SAVE10" {
		t.Fatal("expected normalized uppercase coupon code")
	}
	for _, invalid := range []string{
		strings.Replace(raw, `"save10"`, `"ab"`, 1),
		strings.Replace(raw, `"save10"`, `"bad code!"`, 1),
	} {
		if _, _, _, ok := decodeCreateOrder(strings.NewReader(invalid)); ok {
			t.Fatal("accepted invalid coupon code")
		}
	}
	order := httpapi.Order{TotalMinor: 900}
	if err := attachAppliedCoupon(&order, []byte(`{"code":"SAVE10","title":"خصم","fundingSource":"merchant","discountType":"percent_bps","discountValue":1000,"subtotalMinor":1000,"discountMinor":100,"finalTotalMinor":900}`)); err != nil {
		t.Fatalf("unexpected error attaching coupon: %v", err)
	}
	if !matchesOffers(input, order) {
		t.Fatal("matching coupon was rejected")
	}
	order.AppliedCoupon.Code = "OTHER"
	if matchesOffers(input, order) {
		t.Fatal("mismatched coupon was accepted")
	}
	order.AppliedCoupon = nil
	if matchesOffers(input, order) {
		t.Fatal("missing applied coupon was accepted when input requested one")
	}
}

func TestDeliveryPinInput(t *testing.T) {
	base := `{"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed","storeId":10,"handoverMethod":"delivery","deliveryDestination":{"serviceAreaId":5,"address":"شارع حدة","recipientName":"سعيد علي"%s},"items":[{"itemId":1,"quantity":3}]}`
	for _, tc := range []struct {
		pin   string
		valid bool
	}{
		{`,"latitude":15.3,"longitude":44.2`, true},
		{`,"latitude":0,"longitude":0`, true},
		{`,"latitude":90,"longitude":-180`, true},
		{`,"latitude":91,"longitude":44`, false},
		{`,"latitude":15`, false},
		{`,"latitude":null,"longitude":44`, false},
		{`,"latitude":15,"longitude":181`, false},
		{`,"latitude":"15","longitude":44`, false},
	} {
		input, _, _, ok := decodeCreateOrder(strings.NewReader(fmt.Sprintf(base, tc.pin)))
		if ok != tc.valid {
			t.Errorf("pin %s accepted %v", tc.pin, ok)
			continue
		}
		if ok && (input.DeliveryDestination.Latitude == nil || input.DeliveryDestination.Longitude == nil) {
			t.Errorf("pin %s missing", tc.pin)
		}
	}
}
