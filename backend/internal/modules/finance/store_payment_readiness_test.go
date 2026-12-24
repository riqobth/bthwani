package finance

import (
	"net/url"
	"testing"
)

func TestCheckoutReadinessInputs(t *testing.T) {
	for _, state := range []string{"wallet", "cash", "agreement_gap"} {
		if !validCheckoutReadiness(state) {
			t.Errorf("valid state rejected: %q", state)
		}
	}
	for _, state := range []string{"", "unavailable", "unknown", "CASH"} {
		if validCheckoutReadiness(state) {
			t.Errorf("invalid state accepted: %q", state)
		}
	}
	for _, query := range []url.Values{
		{}, {"currency": {"usd"}}, {"currency": {"USD", "USD"}},
		{"currency": {"USD"}, "extra": {"1"}}, {"currency": {"SAR"}},
	} {
		if validCheckoutCurrencyQuery(query, "USD") {
			t.Errorf("invalid query accepted: %v", query)
		}
	}
	if !validCheckoutCurrencyQuery(url.Values{"currency": {"USD"}}, "USD") {
		t.Fatal("valid query rejected")
	}
}

func TestMerchantStoreReadinessProjection(t *testing.T) {
	for _, data := range []string{
		`{"storeId":7,"gapCurrencies":[]}`,
		`{"storeId":7,"gapCurrencies":["SAR","USD"]}`,
	} {
		if _, ok := parseMerchantStoreReadiness([]byte(data), 7); !ok {
			t.Errorf("valid projection rejected: %s", data)
		}
	}
	for _, data := range []string{
		`null`, `{"storeId":8,"gapCurrencies":[]}`, `{"storeId":7}`,
		`{"storeId":7,"gapCurrencies":null}`, `{"storeId":7,"gapCurrencies":["usd"]}`,
		`{"storeId":7,"gapCurrencies":["USD","USD"]}`, `{"storeId":7,"gapCurrencies":["USD","SAR"]}`,
		`{"storeId":7,"gapCurrencies":[],"versionId":"private"}`, `{"storeId":7,"gapCurrencies":[]}{}`,
	} {
		if _, ok := parseMerchantStoreReadiness([]byte(data), 7); ok {
			t.Errorf("invalid projection accepted: %s", data)
		}
	}
}
