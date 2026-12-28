package notifications

import (
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestValidOfferPriceAlert(t *testing.T) {
	base := httpapi.OfferPriceAlert{ItemId: 8, StoreId: 4, Title: "Rice", Subscribed: true,
		ReferencePriceMinor: 100, ReferenceCurrency: "USD", ReferenceUnit: "unit", ComparisonValid: true}
	if !validOfferPriceAlert(base) {
		t.Fatal("valid price alert rejected")
	}
	for _, change := range []func(*httpapi.OfferPriceAlert){
		func(a *httpapi.OfferPriceAlert) { a.ReferencePriceMinor = 0 },
		func(a *httpapi.OfferPriceAlert) { a.ReferenceCurrency = "usd" },
		func(a *httpapi.OfferPriceAlert) { a.ReferenceUnit = " " },
		func(a *httpapi.OfferPriceAlert) { a.Notified = true },
		func(a *httpapi.OfferPriceAlert) { v := int64(100); a.Notified = true; a.NotifiedPriceMinor = &v },
		func(a *httpapi.OfferPriceAlert) { a.Read = true },
	} {
		v := base
		change(&v)
		if validOfferPriceAlert(v) {
			t.Fatalf("invalid price alert accepted: %+v", v)
		}
	}
	zero := int64(0)
	base.Notified = true
	base.Read = true
	base.NotifiedPriceMinor = &zero
	if !validOfferPriceAlert(base) {
		t.Fatal("zero-price notification rejected")
	}
}

func TestPreferenceRevision(t *testing.T) {
	for _, v := range []string{"0", "1", "9223372036854775806"} {
		if _, ok := parsePreferenceRevision(v); !ok {
			t.Fatalf("valid revision %q rejected", v)
		}
	}
	for _, v := range []string{"", "01", "-1", "9223372036854775807", "1.0"} {
		if _, ok := parsePreferenceRevision(v); ok {
			t.Fatalf("invalid revision %q accepted", v)
		}
	}
}
