package commerce

import (
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestMixedPaymentAllowsPickupWithoutCaptain(t *testing.T) {
	pickup, delivery := httpapi.HandoverMethodPickup, httpapi.HandoverMethodDelivery
	platform, store := httpapi.DeliverySourceBthwani, httpapi.DeliverySourceStore
	data := []byte(`{"walletMinor":40,"cashMinor":60,"currency":"YER","state":"wallet_held"}`)
	for _, tc := range []struct {
		method *httpapi.HandoverMethod
		source *httpapi.DeliverySource
		valid  bool
	}{
		{&pickup, nil, true}, {&delivery, &platform, true}, {&delivery, &store, false}, {&pickup, &platform, false}, {nil, nil, false},
	} {
		order := httpapi.Order{TotalMinor: 100, Currency: "YER", HandoverMethod: tc.method, DeliverySource: tc.source}
		err := attachPaymentSplit(&order, data)
		if (err == nil) != tc.valid {
			t.Fatalf("method %v source %v: %v", tc.method, tc.source, err)
		}
	}
}
