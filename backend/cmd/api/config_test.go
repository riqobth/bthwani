package main

import "testing"

func TestLocalOrigin(t *testing.T) {
	for _, value := range []string{"http://127.0.0.1:1", "http://127.0.0.1:65535"} {
		if u, err := localOrigin(value); err != nil || u.String() != value {
			t.Errorf("valid origin rejected: %s", value)
		}
	}
	for _, value := range []string{"", "http://localhost:123", "http://127.0.0.2:123", "http://[::1]:123", "https://127.0.0.1:123", "http://127.0.0.1", "http://127.0.0.1:0", "http://127.0.0.1:65536", "http://127.0.0.1:0123", "http://127.0.0.1:123/", "http://127.0.0.1:123/?q=x", "http://127.0.0.1:123?", "http://127.0.0.1:123#fragment", "http://127.0.0.1:123#", "http://user@127.0.0.1:123", "http://127.0.0.1:123@external.invalid", "http://127.0.0.1:123/%2f"} {
		if _, err := localOrigin(value); err == nil {
			t.Errorf("invalid origin accepted: %s", value)
		}
	}
}

func TestSyntheticLocalConfig(t *testing.T) {
	valid := func() map[string]string {
		return map[string]string{
			"PROBE_SYNTHETIC_LOCAL": "1",
			"PROBE_IDENTITY_URL":    "http://127.0.0.1:12345",
			"PROBE_RUNTIME_DSN":     "postgres://scope_runtime:fixture@127.0.0.1:23456/stores?sslmode=disable",
		}
	}
	m := valid()
	c, err := loadLocalConfig(func(k string) string { return m[k] })
	if err != nil || c.listen != "127.0.0.1:0" {
		t.Fatal("valid synthetic config rejected")
	}
	for _, tc := range []struct{ key, value string }{
		{"PROBE_SYNTHETIC_LOCAL", ""}, {"PROBE_SYNTHETIC_LOCAL", "true"},
		{"PROBE_IDENTITY_URL", "http://external.invalid:123"},
		{"PROBE_BROWSER_ORIGIN", "http://external.invalid:123"},
		{"PROBE_LISTEN", "0.0.0.0:123"}, {"PROBE_LISTEN", "127.0.0.1:65536"},
		{"PROBE_RUNTIME_DSN", ""}, {"PROBE_RUNTIME_DSN", "postgres://scope_runtime:fixture@127.0.0.1:5432/stores?sslmode=disable"},
		{"PROBE_RUNTIME_DSN", "postgres://scope_runtime:fixture@127.0.0.1:23456/other?sslmode=disable"},
		{"PROBE_RUNTIME_DSN", "postgres://postgres:fixture@127.0.0.1:23456/stores?sslmode=disable"},
		{"PROBE_RUNTIME_DSN", "postgres://scope_runtime:fixture@external.invalid:23456/stores?sslmode=disable"},
		{"PROBE_RUNTIME_DSN", "postgres://scope_runtime:fixture@127.0.0.1:23456,external.invalid:23456/stores?sslmode=disable"},
	} {
		m := valid()
		m[tc.key] = tc.value
		if _, err := loadLocalConfig(func(k string) string { return m[k] }); err == nil {
			t.Errorf("invalid configuration accepted: %s", tc.key)
		}
	}
	m = valid()
	m["PROBE_BROWSER_ORIGIN"] = "http://127.0.0.1:5678"
	m["PROBE_LISTEN"] = "127.0.0.1:5679"
	c, err = loadLocalConfig(func(k string) string { return m[k] })
	if err != nil || c.browserOrigin != m["PROBE_BROWSER_ORIGIN"] || c.listen != m["PROBE_LISTEN"] {
		t.Fatal("explicit local origin not retained")
	}
}
