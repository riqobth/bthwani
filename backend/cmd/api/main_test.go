package main

import (
	"context"
	"encoding/json"
	"io"
	"net"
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
			a := newAPI(nil, "http://127.0.0.1:1", &http.Client{Transport: identityTransport(func(*http.Request) (*http.Response, error) {
				calls++
				t.Fatal("ambiguous or missing credential reached identity provider")
				return nil, nil
			})})
			r := httptest.NewRequest(http.MethodGet, "/stores", nil)
			for _, token := range c.tokens {
				r.Header.Add("X-Session-Token", token)
			}
			if c.cookies != "" {
				r.Header.Set("Cookie", c.cookies)
			}
			r.Header.Set("X-Actor-ID", "123")
			w := httptest.NewRecorder()
			if person, ok := a.RequirePersonID(w, r); ok || person != 0 || calls != 0 {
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
					a := newAPI(nil, "http://127.0.0.1:1", &http.Client{Transport: identityTransport(func(r *http.Request) (*http.Response, error) {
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
					})})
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
					if person, ok := a.RequirePersonID(w, r); ok || person != 0 || calls != 1 {
						t.Fatal("invalid provider session obtained access")
					}
					assertRejection(t, w, c.want, c.code)
				})
			}
		})
	}
}

// Use real local HTTP connections, not a mocked shutdown implementation.
func TestServeUntilStopped(t *testing.T) {
	for _, tc := range []struct {
		name    string
		timeout time.Duration
		finish  bool
	}{
		{"drains in-flight response", time.Second, true},
		{"closes request after deadline", 100 * time.Millisecond, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			l, err := net.Listen("tcp4", "127.0.0.1:0")
			if err != nil {
				t.Fatal(err)
			}
			defer l.Close()
			stop, cancel := context.WithCancel(context.Background())
			defer cancel()
			entered := make(chan struct{})
			draining := make(chan struct{})
			release := make(chan struct{})
			handlerDone := make(chan struct{})
			srv := &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				defer close(handlerDone)
				close(entered)
				select {
				case <-release:
					_, _ = io.WriteString(w, "completed")
				case <-r.Context().Done():
				}
			})}
			defer srv.Close()
			srv.RegisterOnShutdown(func() { close(draining) })
			serverDone := make(chan error, 1)
			go func() { serverDone <- serveUntilStopped(srv, l, stop, tc.timeout) }()
			type result struct {
				body string
				err  error
			}
			clientDone := make(chan result, 1)
			client := &http.Client{Timeout: 3 * time.Second, Transport: &http.Transport{}}
			defer client.CloseIdleConnections()
			go func() {
				resp, err := client.Get("http://" + l.Addr().String())
				if err != nil {
					clientDone <- result{err: err}
					return
				}
				defer resp.Body.Close()
				b, err := io.ReadAll(resp.Body)
				clientDone <- result{body: string(b), err: err}
			}()
			await := func(ch <-chan struct{}, name string) {
				t.Helper()
				select {
				case <-ch:
				case <-time.After(3 * time.Second):
					t.Fatal("timeout waiting for " + name)
				}
			}
			await(entered, "request")
			stoppedAt := time.Now()
			cancel()
			await(draining, "shutdown")
			if tc.finish {
				select {
				case <-handlerDone:
					t.Fatal("in-flight request ended before drain")
				default:
				}
				close(release)
			}
			select {
			case got := <-clientDone:
				if tc.finish && (got.err != nil || got.body != "completed") {
					t.Fatalf("drained response: %+v", got)
				}
				if !tc.finish {
					if got.err == nil {
						t.Fatal("request outlived the drain deadline")
					}
					if e, ok := got.err.(net.Error); ok && e.Timeout() {
						t.Fatalf("client timeout rather than server drain: %v", got.err)
					}
					// Allow scheduling delay, but reject early closure and a
					// substantially longer (e.g. fixed two-second) deadline.
					elapsed := time.Since(stoppedAt)
					if elapsed < tc.timeout || elapsed > tc.timeout+time.Second {
						t.Fatalf("drain duration %v outside [%v, %v]", elapsed, tc.timeout, tc.timeout+time.Second)
					}
				}
			case <-time.After(3 * time.Second):
				t.Fatal("client did not finish")
			}
			await(handlerDone, "handler")
			select {
			case err := <-serverDone:
				if err != nil {
					t.Fatal(err)
				}
			case <-time.After(3 * time.Second):
				t.Fatal("server did not stop")
			}
		})
	}
}

func TestServeUntilStoppedReturnsListenerFailure(t *testing.T) {
	l, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	if err = l.Close(); err != nil {
		t.Fatal(err)
	}
	if err = serveUntilStopped(&http.Server{}, l, context.Background(), time.Second); err == nil {
		t.Fatal("expected listener failure")
	}
}
