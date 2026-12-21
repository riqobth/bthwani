package httpapi

import (
	"net/http/httptest"
	"testing"
)

func TestHistoryQuery(t *testing.T) {
	n := int64(7)
	for _, tc := range []struct {
		query      string
		before, id *int64
		valid      bool
	}{
		{"", nil, nil, true}, {"?before=7", &n, nil, true}, {"?id=7", nil, &n, true},
		{"?before=7&id=7", &n, &n, false}, {"?before=7&before=8", &n, nil, false},
		{"?id=07", nil, &n, false}, {"?id=0", nil, &n, false}, {"?other=7", nil, nil, false},
		{"?id=9007199254740992", nil, &n, false},
	} {
		valid := ValidHistoryQuery(httptest.NewRequest("GET", "/history"+tc.query, nil), tc.before, tc.id)
		if valid != tc.valid {
			t.Errorf("%s: valid=%v", tc.query, valid)
		}
	}
}
