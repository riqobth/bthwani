package httpapi

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestDecodeJSONBody(t *testing.T) {
	type input struct {
		Name     string `json:"name"`
		Revision int    `json:"revision"`
		Policy   struct {
			Enabled bool `json:"enabled"`
		} `json:"policy"`
	}
	const valid = `{"revision":2,"policy":{"enabled":true}}`
	for _, tc := range []struct {
		name, body string
		types      []string
		valid      bool
	}{
		{"valid", valid, []string{"application/json; charset=utf-8"}, true},
		{"missing media type", valid, nil, false},
		{"wrong media type", valid, []string{"text/plain"}, false},
		{"duplicate media type", valid, []string{"application/json", "application/json"}, false},
		{"duplicate field", `{"revision":1,"revision":2}`, []string{"application/json"}, false},
		{"field alias", `{"revision":1,"Revision":2}`, []string{"application/json"}, false},
		{"escaped duplicate", `{"revision":1,"revis\u0069on":2}`, []string{"application/json"}, false},
		{"nested duplicate", `{"policy":{"enabled":true,"Enabled":false}}`, []string{"application/json"}, false},
		{"unknown field", `{"revision":2,"extra":1}`, []string{"application/json"}, false},
		{"unknown nested field", `{"policy":{"extra":1}}`, []string{"application/json"}, false},
		{"trailing value", valid + ` {}`, []string{"application/json"}, false},
		{"trailing garbage", valid + ` garbage`, []string{"application/json"}, false},
		{"null", `null`, []string{"application/json"}, false},
		{"array", `[]`, []string{"application/json"}, false},
		{"invalid UTF-8", "{\"name\":\"\xff\"}", []string{"application/json"}, false},
		{"excessive depth", `{"policy":` + strings.Repeat("[", 66) + strings.Repeat("]", 66) + `}`, []string{"application/json"}, false},
		{"too large", valid + strings.Repeat(" ", 256), []string{"application/json"}, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			r := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tc.body))
			for _, contentType := range tc.types {
				r.Header.Add("Content-Type", contentType)
			}
			var got input
			if ok := DecodeJSONBody(r, 256, &got); ok != tc.valid {
				t.Fatalf("valid = %v, want %v", ok, tc.valid)
			}
			if tc.valid && (got.Revision != 2 || !got.Policy.Enabled) {
				t.Fatalf("unexpected decoded input: %+v", got)
			}
		})
	}
}
