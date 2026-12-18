package catalog

import "testing"

func TestValidGTIN(t *testing.T) {
	for _, tc := range []struct {
		code  string
		valid bool
	}{
		{"04006381333931", true}, {"00036000291452", true}, {"00000096385074", true},
		{"00000000000017", true}, {"00000000000018", false}, {"00000000000000", false},
		{"4006381333931", false}, {"0400638133393x", false},
	} {
		if validGTIN(tc.code) != tc.valid {
			t.Errorf("validGTIN(%q) = %v", tc.code, !tc.valid)
		}
	}
}
