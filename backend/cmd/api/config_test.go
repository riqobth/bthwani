package main

import "testing"

func TestBrowserOriginAllowed(t *testing.T) {
	allowed := []string{"http://127.0.0.1:61001", "http://127.0.0.1:61002"}
	for _, value := range []string{allowed[0], allowed[1]} {
		if !browserOriginAllowed(value, "http://127.0.0.1:60282", allowed) {
			t.Errorf("configured origin rejected: %s", value)
		}
	}
	for _, value := range []string{"http://127.0.0.1:61003", "http://external.invalid:61001"} {
		if browserOriginAllowed(value, "http://127.0.0.1:60282", allowed) {
			t.Errorf("unconfigured origin accepted: %s", value)
		}
	}
	if !browserOriginAllowed("http://127.0.0.1:60282", "http://127.0.0.1:60282", nil) {
		t.Fatal("local API origin rejected when no browser origins are configured")
	}
}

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

func TestLocalBrowserOrigin(t *testing.T) {
	for _, value := range []string{
		"http://127.0.0.1:60279",
		"http://customer.localhost:60279",
		"http://merchant.localhost:60279",
	} {
		if u, err := localBrowserOrigin(value); err != nil || u.String() != value {
			t.Errorf("valid browser origin rejected: %s", value)
		}
	}
	for _, value := range []string{
		"http://localhost:123",
		"http://a.b.localhost:123",
		"https://customer.localhost:60279",
		"http://external.invalid:60279",
		"http://customer.localhost:0",
		"http://customer.localhost:60279/",
		"http://Customer.localhost:60279",
		"http://-bad.localhost:60279",
	} {
		if _, err := localBrowserOrigin(value); err == nil {
			t.Errorf("invalid browser origin accepted: %s", value)
		}
	}
}

func TestSyntheticLocalConfig(t *testing.T) {
	valid := func() map[string]string {
		return map[string]string{
			"BTHWANI_API_SYNTHETIC_LOCAL": "1",
			"BTHWANI_API_IDENTITY_URL":    "http://127.0.0.1:12345",
			"BTHWANI_API_RUNTIME_DSN":     "postgres://scope_runtime:fixture@127.0.0.1:23456/stores?sslmode=disable",
		}
	}
	m := valid()
	c, err := loadLocalConfig(func(k string) string { return m[k] })
	if err != nil || c.listen != "127.0.0.1:0" {
		t.Fatal("valid synthetic config rejected")
	}
	for _, tc := range []struct{ key, value string }{
		{"BTHWANI_API_SYNTHETIC_LOCAL", ""}, {"BTHWANI_API_SYNTHETIC_LOCAL", "true"},
		{"BTHWANI_FCM_PROJECT_ID", "demo-project-123"},
		{"BTHWANI_API_IDENTITY_URL", "http://external.invalid:123"},
		{"BTHWANI_API_BROWSER_ORIGIN", "http://external.invalid:123"},
		{"BTHWANI_API_LISTEN", "0.0.0.0:123"}, {"BTHWANI_API_LISTEN", "127.0.0.1:65536"},
		{"BTHWANI_API_RUNTIME_DSN", ""}, {"BTHWANI_API_RUNTIME_DSN", "postgres://scope_runtime:fixture@127.0.0.1:5432/stores?sslmode=disable"},
		{"BTHWANI_API_RUNTIME_DSN", "postgres://scope_runtime:fixture@127.0.0.1:23456/other?sslmode=disable"},
		{"BTHWANI_API_RUNTIME_DSN", "postgres://postgres:fixture@127.0.0.1:23456/stores?sslmode=disable"},
		{"BTHWANI_API_RUNTIME_DSN", "postgres://scope_runtime:fixture@external.invalid:23456/stores?sslmode=disable"},
		{"BTHWANI_API_RUNTIME_DSN", "postgres://scope_runtime:fixture@127.0.0.1:23456,external.invalid:23456/stores?sslmode=disable"},
	} {
		m := valid()
		m[tc.key] = tc.value
		if _, err := loadLocalConfig(func(k string) string { return m[k] }); err == nil {
			t.Errorf("invalid configuration accepted: %s", tc.key)
		}
	}
	m = valid()
	m["BTHWANI_API_BROWSER_ORIGIN"] = "http://127.0.0.1:5678"
	m["BTHWANI_API_LISTEN"] = "127.0.0.1:5679"
	c, err = loadLocalConfig(func(k string) string { return m[k] })
	if err != nil || len(c.browserOrigins) != 1 || c.browserOrigins[0] != m["BTHWANI_API_BROWSER_ORIGIN"] || c.listen != m["BTHWANI_API_LISTEN"] {
		t.Fatal("explicit local origin not retained")
	}
	m = valid()
	m["BTHWANI_API_BROWSER_ORIGINS"] = "http://127.0.0.1:5678,http://127.0.0.1:5680"
	c, err = loadLocalConfig(func(k string) string { return m[k] })
	if err != nil || len(c.browserOrigins) != 2 || c.browserOrigins[1] != "http://127.0.0.1:5680" {
		t.Fatal("explicit local origins not retained")
	}
	m["BTHWANI_API_BROWSER_ORIGINS"] = "http://127.0.0.1:5678,http://127.0.0.1:5678"
	if _, err = loadLocalConfig(func(k string) string { return m[k] }); err == nil {
		t.Fatal("duplicate local browser origin accepted")
	}
}

func TestSyntheticPayoutTokenConfig(t *testing.T) {
	env := map[string]string{
		"BTHWANI_API_SYNTHETIC_LOCAL":              "1",
		"BTHWANI_API_IDENTITY_URL":                 "http://127.0.0.1:12345",
		"BTHWANI_API_RUNTIME_DSN":                  "postgres://scope_runtime:fixture@127.0.0.1:23456/stores?sslmode=disable",
		"BTHWANI_SYNTHETIC_PAYMENT_PROVIDER_URL":   "http://127.0.0.1:12346",
		"BTHWANI_SYNTHETIC_PAYMENT_PROVIDER_TOKEN": "01234567890123456789012345678901",
	}
	get := func(key string) string { return env[key] }
	env["BTHWANI_SYNTHETIC_PAYMENT_PAYOUT_TOKEN"] = env["BTHWANI_SYNTHETIC_PAYMENT_PROVIDER_TOKEN"]
	if _, err := loadLocalConfig(get); err == nil {
		t.Fatal("shared payout token accepted")
	}
	env["BTHWANI_SYNTHETIC_PAYMENT_PAYOUT_TOKEN"] = "short"
	if _, err := loadLocalConfig(get); err == nil {
		t.Fatal("short payout token accepted")
	}
	env["BTHWANI_SYNTHETIC_PAYMENT_PAYOUT_TOKEN"] = "abcdefghijklmnopqrstuvwxyzABCDEF"
	config, err := loadLocalConfig(get)
	if err != nil || config.payoutToken != env["BTHWANI_SYNTHETIC_PAYMENT_PAYOUT_TOKEN"] {
		t.Fatal("payout token not configured")
	}
}
