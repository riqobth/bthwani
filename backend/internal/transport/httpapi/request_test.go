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

func TestDecodeStringFields(t *testing.T) {
	for _, tc := range []struct {
		body string
		ok   bool
	}{
		{`{"action":"save","revision":"1"}`, true},
		{`{"action":"save"}`, false},
		{`{"action":"save","action":"delete","revision":"1"}`, false},
		{`{"action":"save","revision":1}`, false},
		{`{"action":"save","revision":null}`, false},
		{`{"action":"save","revision":"1","extra":"x"}`, false},
		{`{"action":"save","revision":"1"}{}`, false},
		{"{\"action\":\"\xff\"}", false},
	} {
		_, ok := DecodeStringFields(strings.NewReader(tc.body), 100, "action", "revision")
		if ok != tc.ok {
			t.Errorf("DecodeStringFields(%q) = %v, want %v", tc.body, ok, tc.ok)
		}
	}
	fields, ok := DecodeAllowedStringFields(strings.NewReader(`{"action":"save"}`), 100, "action", "revision")
	if !ok || fields["action"] != "save" {
		t.Fatalf("optional fields: %v, %v", fields, ok)
	}
}

func TestParseStrictInt32Boundaries(t *testing.T) {
	for _, tc := range []struct {
		value string
		want  int32
		ok    bool
	}{
		{"0", 0, false},
		{"1", 1, true},
		{"2000000000", 2000000000, true},
		{"2000000001", 0, false},
		{"2147483648", 0, false},
		{"999999999999999999999", 0, false},
		{"01", 0, false},
		{"1.0", 0, false},
	} {
		got, ok := ParseStrictInt32(json.Number(tc.value), 1, 2000000000)
		if got != tc.want || ok != tc.ok {
			t.Errorf("ParseStrictInt32(%q) = %d, %v; want %d, %v", tc.value, got, ok, tc.want, tc.ok)
		}
	}
}

func TestDecodeSetCaptainStateInput(t *testing.T) {
	for _, tc := range []struct {
		body string
		ok   bool
	}{
		{`{"active":true}`, true},
		{`{"active":true,"service":"delivery"}`, true},
		{`{"active":true,"service":"passenger"}`, true},
		{`{"active":true,"rejectRequest":true}`, true},
		{`{"active":true,"service":"both"}`, false},
		{`{"active":true,"service":null}`, false},
		{`{"active":true,"rejectRequest":"yes"}`, false},
		{`{"active":true,"service":"delivery","service":"passenger"}`, false},
	} {
		_, ok := DecodeSetCaptainStateInput(strings.NewReader(tc.body))
		if ok != tc.ok {
			t.Errorf("DecodeSetCaptainStateInput(%s) = %v, want %v", tc.body, ok, tc.ok)
		}
	}
}
