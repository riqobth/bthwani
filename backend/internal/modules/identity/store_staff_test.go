package identity

import (
	"strings"
	"testing"
)

func TestDecodeGrantStoreStaffRequiresRevision(t *testing.T) {
	tests := []struct {
		name, body string
		valid      bool
		revision   int64
	}{
		{"new", `{"personId":23,"role":"orders","expectedRevision":0}`, true, 0},
		{"existing", `{"personId":23,"role":"catalog","expectedRevision":7}`, true, 7},
		{"missing", `{"personId":23,"role":"orders"}`, false, 0},
		{"null", `{"personId":23,"role":"orders","expectedRevision":null}`, false, 0},
		{"negative", `{"personId":23,"role":"orders","expectedRevision":-1}`, false, 0},
		{"unsafe", `{"personId":23,"role":"orders","expectedRevision":9007199254740992}`, false, 0},
		{"unknown role", `{"personId":23,"role":"owner","expectedRevision":0}`, false, 0},
		{"extra field", `{"personId":23,"role":"orders","expectedRevision":0,"active":true}`, false, 0},
		{"trailing value", `{"personId":23,"role":"orders","expectedRevision":0}{}`, false, 0},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			body, ok := decodeGrantStoreStaff(strings.NewReader(tt.body))
			if ok != tt.valid || ok && body.ExpectedRevision != tt.revision {
				t.Fatalf("valid=%v revision=%d", ok, body.ExpectedRevision)
			}
		})
	}
}
