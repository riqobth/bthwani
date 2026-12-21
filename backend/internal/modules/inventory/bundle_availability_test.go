package inventory

import (
	"strings"
	"testing"
)

func TestBundleComponents(t *testing.T) {
	for _, raw := range []string{
		`{"components":[]}`,
		`{"components":[{"itemId":1,"quantity":1},{"itemId":1,"quantity":2}]}`,
		`{"components":[{"itemId":1,"quantity":1,"quantity":2}]}`,
		`{"components":[{"itemId":1,"quantity":1}],"components":[]}`,
		`{"components":[{"itemId":9007199254740992,"quantity":1}]}`,
		`{"components":[{"itemId":1,"quantity":1.0}]}`,
		`{"components":[{"itemId":1,"quantity":10001}]}`,
		`{"components":[{"itemId":1,"quantity":1,"other":0}]}`,
		`{"components":[{"itemId":1,"quantity":1}]} null`,
	} {
		if _, _, ok := bundleComponents(strings.NewReader(raw)); ok {
			t.Errorf("accepted %s", raw)
		}
	}
	ids, units, ok := bundleComponents(strings.NewReader(`{"components":[{"itemId":9007199254740991,"quantity":10000},{"itemId":2,"quantity":1}]}`))
	if !ok || len(ids) != 2 || ids[0] != 9007199254740991 || units[0] != 10000 || units[1] != 1 {
		t.Fatal(ids, units, ok)
	}
}
