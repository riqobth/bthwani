package merchants

import (
	"strings"
	"testing"
)

func TestStoreSuspensionValidation(t *testing.T) {
	for _, reason := range []string{"سبب تجريبي", strings.Repeat("😀", 500)} {
		if !validSuspensionReason(reason) {
			t.Errorf("valid reason rejected: %q", reason)
		}
	}
	for _, reason := range []string{"", " reason", "reason ", "line\nbreak", "control\u007f", strings.Repeat("😀", 501)} {
		if validSuspensionReason(reason) {
			t.Errorf("invalid reason accepted: %q", reason)
		}
	}
	reason := "سبب"
	cases := []struct {
		value storeSuspension
		valid bool
	}{
		{storeSuspension{StoreID: 1, Revision: "0", State: "active"}, true},
		{storeSuspension{StoreID: 1, Revision: "0", State: "suspended", Reason: &reason}, false},
		{storeSuspension{StoreID: 1, Revision: "1", State: "suspended", Reason: &reason}, true},
		{storeSuspension{StoreID: 1, Revision: "2", State: "active"}, false},
		{storeSuspension{StoreID: 2, Revision: "1", State: "suspended", Reason: &reason}, false},
		{storeSuspension{StoreID: 1, Revision: "01", State: "suspended", Reason: &reason}, false},
	}
	for _, c := range cases {
		if got := validStoreSuspension(c.value, 1); got != c.valid {
			t.Errorf("%+v: got %v", c.value, got)
		}
	}
}
