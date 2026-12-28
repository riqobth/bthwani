package content

import (
	"encoding/json"
	"strings"
	"testing"
	"time"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestStorePageText(t *testing.T) {
	for _, tc := range []struct {
		text  string
		valid bool
	}{
		{"", true}, {"نص\nفقرة", true}, {strings.Repeat("أ", 8000), true},
		{strings.Repeat("أ", 8001), false}, {" نص", false}, {"نص\r", false}, {"نص\x00", false}, {"نص\tفقرة", false},
	} {
		if got := validPageText(tc.text); got != tc.valid {
			t.Errorf("validPageText(%q) = %v, want %v", tc.text[:min(len(tc.text), 30)], got, tc.valid)
		}
	}
}

func TestStorePageReadback(t *testing.T) {
	p := httpapi.StorePage{StoreId: 10, Kind: "returns", Revision: 2, Status: "published", Arabic: "إرجاع", EffectiveAt: time.Now().UTC()}
	encode := func(pages ...httpapi.StorePage) []byte {
		b, err := json.Marshal(pages)
		if err != nil {
			t.Fatal(err)
		}
		return b
	}
	if !validPages(encode(p), 10, "", true, 6) || validPages(encode(p), 11, "", true, 6) ||
		validPages(encode(p, p), 10, "", true, 6) || validPages(encode(p, p), 10, "returns", false, 50) {
		t.Fatal("invalid Store page identity or revision was accepted")
	}
	old := p
	old.Revision = 1
	if !validPages(encode(p, old), 10, "returns", false, 50) || validPages(encode(old, p), 10, "returns", false, 50) {
		t.Fatal("history order was not enforced")
	}
	p.Status = "withdrawn"
	p.Arabic = ""
	if !validPages(encode(p), 10, "", false, 6) || validPages(encode(p), 10, "", true, 6) {
		t.Fatal("withdrawn page was publicly visible")
	}
}
