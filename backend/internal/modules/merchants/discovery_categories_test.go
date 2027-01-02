package merchants

import (
	"strings"
	"testing"
)

func TestDiscoveryCategoryParentMayBeNull(t *testing.T) {
	for _, key := range []string{"requestId", "revision"} {
		body := `{"` + key + `":"value","nameAr":"حجوزات","destination":"reservations","icon":"tag","sortOrder":1,"active":true,"parentId":null}`
		fields, ok := decodeDiscoveryCategoryFields(strings.NewReader(body), key)
		if !ok || fields["parentId"] != nil {
			t.Fatalf("%s: root category rejected", key)
		}
	}
}
