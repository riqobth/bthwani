package merchants

import (
	"strings"
	"testing"
)

func TestDecodeDraft(t *testing.T) {
	const key = `"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed"`
	valid := `{"name":"متجر",` + key + `}`
	if input, ok := decodeDraft(strings.NewReader(valid)); !ok || input.Name != "متجر" {
		t.Fatal("valid draft rejected")
	}
	for _, raw := range []string{valid + "{}", valid + strings.Repeat(" ", 4096), `{}`, `{"name":"a","name":"b",` + key + `}`, `{"name":"a","owner":1,` + key + `}`, `{"name":"a","requestId":"bad"}`, `{"name":"  ",` + key + `}`, `{"name":"x\u0000y",` + key + `}`, strings.Replace(valid, "متجر", strings.Repeat("ب", 101), 1)} {
		if _, ok := decodeDraft(strings.NewReader(raw)); ok {
			t.Error("invalid draft accepted")
		}
	}
}
