package httpapi

import (
	"strings"
	"testing"
)

func TestStrictObjectRejectsDuplicateNestedProofKeys(t *testing.T) {
	for _, body := range []string{
		`{"items":[{"proof":{"kind":"mass","kind":"volume"}}]}`,
		`{"items":[{"proof":{"kind":"mass","ki\u006ed":"mass"}}]}`,
		`{"items":[],"items":[]}`, `{"items":[]} {}`,
	} {
		if _, ok := DecodeStrictObjectFieldsWithOptional(strings.NewReader(body), 1024, []string{"items"}, nil); ok {
			t.Fatalf("accepted ambiguous JSON: %s", body)
		}
	}
	if _, ok := DecodeStrictObjectFieldsWithOptional(strings.NewReader(`{"items":[{"proof":{"kind":"mass"}}]}`), 1024, []string{"items"}, nil); !ok {
		t.Fatal("rejected unambiguous JSON")
	}
}
