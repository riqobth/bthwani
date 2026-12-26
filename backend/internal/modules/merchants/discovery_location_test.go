package merchants

import (
	"math"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgtype"
)

func TestDiscoveryLocationInput(t *testing.T) {
	for _, tc := range []struct {
		body  string
		valid bool
	}{
		{`{"revision":"0","profileRevision":"3","latitude":15.3,"longitude":44.2}`, true},
		{`{"revision":"1","profileRevision":"3","latitude":null,"longitude":null}`, true},
		{`{"revision":"1","profileRevision":"3","latitude":15,"longitude":null}`, false},
		{`{"revision":"1","profileRevision":"3","latitude":91,"longitude":44}`, false},
		{`{"revision":"1","profileRevision":"3","latitude":15,"longitude":181}`, false},
		{`{"revision":"01","profileRevision":"3","latitude":15,"longitude":44}`, false},
		{`{"revision":"1","profileRevision":"0","latitude":15,"longitude":44}`, false},
		{`{"revision":"1","profileRevision":"3","latitude":15,"latitude":16,"longitude":44}`, false},
		{`{"revision":"1","profileRevision":"3","latitude":1e999,"longitude":44}`, false},
	} {
		req := httptest.NewRequest("PUT", "/", strings.NewReader(tc.body))
		_, _, _, _, valid := decodeDiscoveryLocation(req)
		if valid != tc.valid {
			t.Errorf("%s: got %v", tc.body, valid)
		}
	}
}
func TestDiscoveryPointProjection(t *testing.T) {
	for _, tc := range []struct {
		a, b           pgtype.Float8
		valid, present bool
	}{
		{pgtype.Float8{}, pgtype.Float8{}, true, false},
		{pgtype.Float8{Float64: 0, Valid: true}, pgtype.Float8{Float64: 180, Valid: true}, true, true},
		{pgtype.Float8{Float64: 15, Valid: true}, pgtype.Float8{}, false, false},
		{pgtype.Float8{Float64: math.NaN(), Valid: true}, pgtype.Float8{Float64: 0, Valid: true}, false, false},
	} {
		point, valid := discoveryPoint(tc.a, tc.b)
		if valid != tc.valid || (point != nil) != tc.present {
			t.Errorf("unexpected point %v, valid %v", point, valid)
		}
	}
}
