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

func TestBundlePreviewLocation(t *testing.T) {
	const id = "10000000-0000-4000-8000-000000000001"
	for _, raw := range []string{
		`{"branchId":"` + id + `","components":[{"itemId":1,"quantity":2}]}`,
		`{"components":[{"itemId":1,"quantity":2}],"branchId":"` + id + `"}`,
	} {
		ids, units, branch, ok := bundlePreviewInput(strings.NewReader(raw))
		if !ok || len(ids) != 1 || ids[0] != 1 || units[0] != 2 || !branch.Valid {
			t.Errorf("rejected %s", raw)
		}
	}
	for _, raw := range []string{
		`{"components":[{"itemId":1,"quantity":2}],"branchId":null}`,
		`{"components":[{"itemId":1,"quantity":2}],"branchId":"bad"}`,
		`{"components":[{"itemId":1,"quantity":2}],"branchId":"` + id + `","branchId":"` + id + `"}`,
		`{"components":[{"itemId":1,"quantity":2,"quantity":3}],"branchId":"` + id + `"}`,
		`{"components":[{"itemId":1,"quantity":2}],"extra":1}`,
	} {
		if _, _, _, ok := bundlePreviewInput(strings.NewReader(raw)); ok {
			t.Errorf("accepted %s", raw)
		}
	}
}
