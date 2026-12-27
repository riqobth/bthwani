package httpapi

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestDecodeStrictObjectFieldsWithOptional(t *testing.T) {
	tests := []struct {
		name     string
		body     string
		limit    int
		accepted bool
	}{
		{"required and optional", `{"quantity":3,"details":{"unit":"kg"}}`, 100, true},
		{"required only", `{"quantity":3}`, 100, true},
		{"missing required", `{"details":{}}`, 100, false},
		{"unexpected field", `{"quantity":3,"extra":1}`, 100, false},
		{"repeated nested field", `{"quantity":3,"details":{"unit":"kg","unit":"g"}}`, 100, false},
		{"trailing value", `{"quantity":3} {}`, 100, false},
		{"size limit", `{"quantity":3}`, 5, false},
		{"null required", `{"quantity":null}`, 100, false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			fields, ok := DecodeStrictObjectFieldsWithOptional(
				strings.NewReader(tt.body), tt.limit, []string{"quantity"}, []string{"details"},
			)
			if ok != tt.accepted {
				t.Fatalf("accepted = %v, want %v", ok, tt.accepted)
			}
			if ok && fields["quantity"] != json.Number("3") {
				t.Fatalf("quantity = %v, want exact JSON number", fields["quantity"])
			}
		})
	}
}
