package identity

import (
	"crypto/sha256"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type sessionTransport func(*http.Request) (*http.Response, error)

func (f sessionTransport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func TestRevokeOtherSessionsUsesOnlyTheVerifiedCredential(t *testing.T) {
	const subject = "11111111-1111-4111-8111-111111111111"
	scope := fmt.Sprintf("%x", sha256.Sum256([]byte("merchant-draft:"+subject)))
	for _, tc := range []struct {
		name, scope, cookie, token          string
		providerStatus, want, reads, writes int
	}{
		{"browser", scope, "ory_kratos_session=fixture-a; unrelated=fixture", "", 200, 204, 1, 1},
		{"native", scope, "", "fixture-a", 200, 204, 1, 1},
		{"missing scope", "", "ory_kratos_session=fixture-a", "", 200, 400, 0, 0},
		{"changed account", strings.Repeat("b", 64), "ory_kratos_session=fixture-a", "", 200, 403, 1, 0},
		{"mixed credentials", scope, "ory_kratos_session=fixture-a", "fixture-b", 200, 401, 0, 0},
		{"uncertain command", scope, "ory_kratos_session=fixture-a", "", 503, 503, 1, 1},
	} {
		t.Run(tc.name, func(t *testing.T) {
			reads, writes := 0, 0
			client := &http.Client{Transport: sessionTransport(func(r *http.Request) (*http.Response, error) {
				if tc.token != "" {
					if r.Header.Get("X-Session-Token") != tc.token || r.Header.Get("Cookie") != "" {
						t.Fatal("incorrect native credential")
					}
				} else if r.Header.Get("Cookie") != "ory_kratos_session=fixture-a" || r.Header.Get("X-Session-Token") != "" {
					t.Fatal("incorrect browser credential")
				}
				status, body := 200, ""
				if r.Method == "GET" && r.URL.Path == "/sessions/whoami" {
					reads++
					body = fmt.Sprintf(`{"active":true,"expires_at":%q,"identity":{"id":%q,"state":"active"}}`, time.Now().Add(time.Hour).UTC().Format(time.RFC3339), subject)
				} else if r.Method == "DELETE" && r.URL.Path == "/sessions" {
					writes++
					status, body = tc.providerStatus, `{"count":2}`
				} else {
					t.Fatal("unexpected provider request")
				}
				return &http.Response{StatusCode: status, Body: io.NopCloser(strings.NewReader(body)), Header: make(http.Header)}, nil
			})}
			a := New(nil, "http://127.0.0.1:1", client)
			r := httptest.NewRequest("POST", "/me/sessions/revoke-others", nil)
			if tc.scope != "" {
				r.Header.Set("X-Merchant-Context", tc.scope)
			}
			if tc.cookie != "" {
				r.Header.Set("Cookie", tc.cookie)
			}
			if tc.token != "" {
				r.Header.Set("X-Session-Token", tc.token)
			}
			w := httptest.NewRecorder()
			a.RevokeOtherAccountSessions(w, r, httpapi.RevokeOtherAccountSessionsParams{})
			if w.Code != tc.want || reads != tc.reads || writes != tc.writes {
				t.Fatalf("status %d reads %d writes %d", w.Code, reads, writes)
			}
		})
	}
}
