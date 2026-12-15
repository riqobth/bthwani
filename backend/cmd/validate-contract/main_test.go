package main

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestRunContractValidation(t *testing.T) {
	dir := t.TempDir()
	write := func(name, content string) string {
		t.Helper()
		path := filepath.Join(dir, name)
		if err := os.WriteFile(path, []byte(content), 0600); err != nil {
			t.Fatal(err)
		}
		return path
	}
	malformed := write("malformed.json", "{")
	invalid := write("invalid.json", `{"openapi":"3.0.3","info":{"title":"Example","version":"1"},"paths":{"/items":{"get":{"operationId":"items","responses":{}}}}}`)
	valid := filepath.Join("..", "..", "contracts", "http", "openapi.json")
	for _, tt := range []struct {
		name       string
		args       []string
		code       int
		diagnostic string
	}{
		{"missing argument", nil, 2, "usage:"},
		{"extra argument", []string{valid, valid}, 2, "usage:"},
		{"missing file", []string{filepath.Join(dir, "absent.json")}, 1, "absent.json"},
		{"malformed JSON", []string{malformed}, 1, ""},
		{"invalid OpenAPI semantics", []string{invalid}, 1, "responses"},
		{"canonical contract", []string{valid}, 0, ""},
	} {
		t.Run(tt.name, func(t *testing.T) {
			var stdout, stderr bytes.Buffer
			if got := run(tt.args, &stdout, &stderr); got != tt.code {
				t.Fatalf("exit %d, want %d; stdout=%q stderr=%q", got, tt.code, stdout.String(), stderr.String())
			}
			if tt.code == 0 {
				if stdout.String() != "PASS canonical OpenAPI validation\n" || stderr.Len() != 0 {
					t.Fatalf("unexpected success output: stdout=%q stderr=%q", stdout.String(), stderr.String())
				}
			} else if stdout.Len() != 0 || stderr.Len() == 0 || !strings.Contains(stderr.String(), tt.diagnostic) {
				t.Fatalf("invalid failure evidence: stdout=%q stderr=%q", stdout.String(), stderr.String())
			}
		})
	}
}
