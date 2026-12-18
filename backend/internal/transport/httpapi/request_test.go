package httpapi

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestRequestSyntaxAtTransportOwner(t *testing.T) {
	for _, raw := range []string{`{"a":1,"a":2}`, `{"a":null}`, `{"a":1,"extra":2}`, `{"a":1}{}`, `{}`} {
		if _, ok := DecodeObjectFields(strings.NewReader(raw), 100, "a"); ok {
			t.Errorf("invalid object accepted: %s", raw)
		}
	}
	if fields, ok := DecodeObjectFields(strings.NewReader(`{"a":1}`), 100, "a"); !ok || fields["a"] != json.Number("1") {
		t.Fatal("valid exact object rejected")
	}
	for _, raw := range []string{`{"a":1}`, `{"a":1,"b":true}`} {
		if _, ok := DecodeObjectFieldsWithOptional(strings.NewReader(raw), 100, []string{"a"}, []string{"b"}); !ok {
			t.Errorf("valid optional object rejected: %s", raw)
		}
	}
	for _, raw := range []string{`{"b":true}`, `{"a":1,"extra":2}`, `{"a":1,"a":2}`} {
		if _, ok := DecodeObjectFieldsWithOptional(strings.NewReader(raw), 100, []string{"a"}, []string{"b"}); ok {
			t.Errorf("invalid optional object accepted: %s", raw)
		}
	}
	for _, raw := range []string{"01", "1.0", "1e0", "-1", "9007199254740992"} {
		if _, ok := ParseStrictInt64(json.Number(raw), 0, 9007199254740991); ok {
			t.Errorf("invalid integer accepted: %s", raw)
		}
	}
	if n, ok := ParseStrictInt32(json.Number("0"), 0, 10); !ok || n != 0 {
		t.Fatal("valid zero rejected")
	}
	if ValidSafeID(0) || ValidSafeID(9007199254740992) || !ValidSafeID(9007199254740991) {
		t.Fatal("safe ID boundaries changed")
	}
	r := httptest.NewRequest(http.MethodPost, "/", nil)
	r.Header.Set("Content-Type", "application/json")
	if !ValidJSONContentType(r) {
		t.Fatal("valid content type rejected")
	}
	r.Header.Add("Content-Type", "application/json")
	if ValidJSONContentType(r) {
		t.Fatal("ambiguous content type accepted")
	}
}

func TestSharedErrorResponse(t *testing.T) {
	for status, code := range map[int]ErrorCode{400: InvalidInput, 401: Unauthorized, 403: Forbidden, 404: NotFound, 409: Conflict, 503: Unavailable} {
		w := httptest.NewRecorder()
		WriteError(w, status)
		var body Error
		if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil || w.Code != status || body.Code != code ||
			w.Header().Get("Content-Type") != "application/json" || w.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("incorrect error response for %d: %v", status, err)
		}
	}
}

func TestNullableObjectFields(t *testing.T) {
	for _, tc := range []struct {
		body  string
		valid bool
	}{
		{`{"revision":"1","accent":null}`, true},
		{`{"revision":null,"accent":null}`, false},
		{`{"revision":"1"}`, false},
		{`{"revision":"1","accent":null,"accent":"#176344"}`, false},
	} {
		_, ok := DecodeNullableObjectFields(strings.NewReader(tc.body), 1024, []string{"accent"}, "revision", "accent")
		if ok != tc.valid {
			t.Errorf("%s: got %v", tc.body, ok)
		}
	}
}
