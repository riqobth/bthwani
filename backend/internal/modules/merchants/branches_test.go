package merchants

import (
	"strings"
	"testing"
)

func TestDecodeBranch(t *testing.T) {
	valid := `{"name":"فرع","address":"شارع 12","serviceAreaId":7,"enabled":false,"revision":"0"}`
	got, revision, ok := decodeBranch(strings.NewReader(valid))
	if !ok || revision != 0 || got.ServiceAreaId != 7 || got.Enabled {
		t.Fatalf("invalid decoded branch: %#v / %d / %t", got, revision, ok)
	}
	for _, edit := range [][2]string{
		{`"revision":"0"`, `"revision":"00"`},
		{`"revision":"0"`, `"revision":"9223372036854775808"`},
		{`"serviceAreaId":7`, `"serviceAreaId":7.5`},
		{`"serviceAreaId":7`, `"serviceAreaId":9007199254740992`},
		{`"enabled":false`, `"enabled":null`},
		{`"enabled":false`, `"enabled":false,"enabled":true`},
		{`"enabled":false`, `"enabled":false,"eligibleForCheckout":true`},
		{`"name":"فرع"`, `"name":" فرع "`},
		{`"address":"شارع 12"`, `"address":"شارع\n12"`},
	} {
		if _, _, ok := decodeBranch(strings.NewReader(strings.Replace(valid, edit[0], edit[1], 1))); ok {
			t.Fatalf("accepted invalid field %s", edit[1])
		}
	}
}
