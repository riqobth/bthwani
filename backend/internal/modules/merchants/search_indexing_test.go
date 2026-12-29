package merchants

import (
	"strings"
	"testing"
	"unicode/utf8"
)

func TestStoreSearchMetadata(t *testing.T) {
	fallback := storeSearchMetadata(7, "متجر", "", false)
	if fallback.Path != "/store/7" || fallback.Robots != "noindex,follow" || !strings.Contains(fallback.Description, "متجر") {
		t.Fatalf("fallback: %+v", fallback)
	}
	seo := storeSearchMetadata(7, "متجر", "  وصف المتجر\n مع تفاصيل  ", true)
	if seo.Description != "وصف المتجر مع تفاصيل" || seo.Robots != "index,follow" {
		t.Fatalf("published: %+v", seo)
	}
	long := storeSearchMetadata(7, "متجر", strings.Repeat("界", 200), true)
	if utf8.RuneCountInString(long.Description) != 160 || !utf8.ValidString(long.Description) {
		t.Fatalf("invalid description: %q", long.Description)
	}
}
