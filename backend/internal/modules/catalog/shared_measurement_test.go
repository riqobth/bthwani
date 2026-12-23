package catalog

import "testing"

func TestParseOfferMeasurement(t *testing.T) {
	for _, raw := range []string{
		`{"kind":"mass","baseAmount":250,"availableBase":1000,"rateMinor":800}`,
		`{"kind":"volume","baseAmount":1,"availableBase":0,"rateMinor":0}`,
		`{"kind":"length","baseAmount":9007199254740991,"availableBase":9007199254740991,"rateMinor":9007199254740991}`,
	} {
		if _, ok := parseOfferMeasurement([]byte(raw)); !ok {
			t.Errorf("rejected valid measurement %s", raw)
		}
	}
	for _, raw := range []string{
		`null`,
		`{"kind":"mass","kind":"volume","baseAmount":1,"availableBase":0,"rateMinor":0}`,
		`{"kind":"mass","baseAmount":0,"availableBase":0,"rateMinor":0}`,
		`{"kind":"mass","baseAmount":1.0,"availableBase":0,"rateMinor":0}`,
		`{"kind":"mass","baseAmount":1,"availableBase":-1,"rateMinor":0}`,
		`{"kind":"mass","baseAmount":1,"availableBase":0,"rateMinor":9007199254740992}`,
		`{"kind":"unit","baseAmount":1,"availableBase":0,"rateMinor":0}`,
		`{"kind":"mass","baseAmount":1,"availableBase":0,"rateMinor":0,"extra":1}`,
		`{"kind":"mass","baseAmount":1,"availableBase":0}`,
	} {
		if _, ok := parseOfferMeasurement([]byte(raw)); ok {
			t.Errorf("accepted invalid measurement %s", raw)
		}
	}
}
