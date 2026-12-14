package main

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type identityTransport func(*http.Request) (*http.Response, error)

func (f identityTransport) RoundTrip(r *http.Request) (*http.Response, error) {
	return f(r)
}

func assertRejection(t *testing.T, w *httptest.ResponseRecorder, status int, code httpapi.ErrorCode) {
	t.Helper()
	if w.Code != status {
		t.Fatalf("status = %d, want %d", w.Code, status)
	}
	if w.Header().Get("Cache-Control") != "no-store" || w.Header().Get("Content-Type") != "application/json" {
		t.Fatal("rejection must be uncached JSON")
	}
	var got httpapi.Error
	if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil || got.Code != code {
		t.Fatalf("unexpected rejection: %v, %v", got, err)
	}
}

func TestActorRejectsAmbiguousCredentialsBeforeProvider(t *testing.T) {
	cases := []struct {
		name    string
		tokens  []string
		cookies string
	}{
		{name: "missing"},
		{name: "empty native", tokens: []string{""}},
		{name: "duplicate native", tokens: []string{"fixture-a", "fixture-b"}},
		{name: "comma native", tokens: []string{"fixture-a,fixture-b"}},
		{name: "space native", tokens: []string{"fixture a"}},
		{name: "oversized native", tokens: []string{strings.Repeat("x", 4097)}},
		{name: "mixed native and browser", tokens: []string{"fixture-a"}, cookies: "ory_kratos_session=fixture-b"},
		{name: "empty browser", cookies: "ory_kratos_session="},
		{name: "duplicate browser", cookies: "ory_kratos_session=fixture-a; ory_kratos_session=fixture-b"},
		{name: "oversized browser", cookies: "ory_kratos_session=" + strings.Repeat("x", 8193)},
		{name: "unrelated cookie", cookies: "unrelated=fixture"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			calls := 0
			a := api{identityURL: "http://127.0.0.1:1", client: &http.Client{Transport: identityTransport(func(*http.Request) (*http.Response, error) {
				calls++
				t.Fatal("ambiguous or missing credential reached identity provider")
				return nil, nil
			})}}
			r := httptest.NewRequest(http.MethodGet, "/stores", nil)
			for _, token := range c.tokens {
				r.Header.Add("X-Session-Token", token)
			}
			if c.cookies != "" {
				r.Header.Set("Cookie", c.cookies)
			}
			r.Header.Set("X-Actor-ID", "123")
			w := httptest.NewRecorder()
			if person, ok := a.actor(w, r); ok || person != 0 || calls != 0 {
				t.Fatal("rejected actor obtained access")
			}
			assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
		})
	}
}

func TestActorRejectsProviderFailureAndInvalidSession(t *testing.T) {
	future := time.Now().Add(time.Hour).UTC().Format(time.RFC3339)
	past := time.Now().Add(-time.Hour).UTC().Format(time.RFC3339)
	sessionBody := func(active bool, expiry, id, state string) string {
		body, err := json.Marshal(map[string]any{
			"active": active, "expires_at": expiry,
			"identity": map[string]string{"id": id, "state": state},
		})
		if err != nil {
			panic(err)
		}
		return string(body)
	}
	id := "11111111-1111-4111-8111-111111111111"
	cases := []struct {
		name           string
		providerStatus int
		body           string
		want           int
		code           httpapi.ErrorCode
	}{
		{"provider unauthorized", 401, "{}", 401, httpapi.Unauthorized},
		{"provider forbidden", 403, "{}", 401, httpapi.Unauthorized},
		{"provider unavailable", 503, "{}", 503, httpapi.Unavailable},
		{"invalid JSON", 200, "{", 503, httpapi.Unavailable},
		{"inactive", 200, sessionBody(false, future, id, "active"), 401, httpapi.Unauthorized},
		{"expired", 200, sessionBody(true, past, id, "active"), 401, httpapi.Unauthorized},
		{"invalid identity", 200, sessionBody(true, future, "invalid", "active"), 401, httpapi.Unauthorized},
		{"nil identity", 200, sessionBody(true, future, "00000000-0000-0000-0000-000000000000", "active"), 401, httpapi.Unauthorized},
		{"inactive identity", 200, sessionBody(true, future, id, "inactive"), 401, httpapi.Unauthorized},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			for _, browser := range []bool{false, true} {
				name := "native"
				if browser {
					name = "browser"
				}
				t.Run(name, func(t *testing.T) {
					calls := 0
					a := api{identityURL: "http://127.0.0.1:1", client: &http.Client{Transport: identityTransport(func(r *http.Request) (*http.Response, error) {
						calls++
						if r.Method != http.MethodGet || r.URL.Path != "/sessions/whoami" || r.Header.Get("X-Actor-ID") != "" || r.Header.Get("Authorization") != "" {
							t.Fatal("unexpected provider request")
						}
						if browser {
							if r.Header.Get("Cookie") != "ory_kratos_session=fixture" || r.Header.Get("X-Session-Token") != "" {
								t.Fatal("browser credential boundary violated")
							}
						} else if r.Header.Get("X-Session-Token") != "fixture" || r.Header.Get("Cookie") != "" {
							t.Fatal("native credential boundary violated")
						}
						return &http.Response{StatusCode: c.providerStatus, Body: io.NopCloser(strings.NewReader(c.body)), Header: make(http.Header)}, nil
					})}}
					r := httptest.NewRequest(http.MethodGet, "/stores", nil)
					r.Header.Set("X-Actor-ID", "123")
					r.Header.Set("Authorization", "Bearer unrelated")
					r.Header.Set("Cookie", "unrelated=fixture")
					if browser {
						r.Header.Set("Cookie", "unrelated=fixture; ory_kratos_session=fixture")
					} else {
						r.Header.Set("X-Session-Token", "fixture")
					}
					w := httptest.NewRecorder()
					if person, ok := a.actor(w, r); ok || person != 0 || calls != 1 {
						t.Fatal("invalid provider session obtained access")
					}
					assertRejection(t, w, c.want, c.code)
				})
			}
		})
	}
}
