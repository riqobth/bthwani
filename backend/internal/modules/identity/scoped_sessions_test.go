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

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestScopedSessionActions(t *testing.T) {
	const subject = "11111111-1111-4111-8111-111111111111"
	const current = "22222222-2222-4222-8222-222222222222"
	const other = "33333333-3333-4333-8333-333333333333"
	scope := fmt.Sprintf("%x", sha256.Sum256([]byte("merchant-draft:"+subject)))
	for _, tc := range []struct {
		name, action, scope string
		want                int
		paths               []string
	}{
		{"list", "list", scope, 200, []string{"/sessions/whoami", "/sessions/whoami", "/sessions"}},
		{"revoke", "revoke", scope, 204, []string{"/sessions/whoami", "/sessions/whoami", "/sessions/" + other}},
		{"current denied", "current", scope, 400, []string{"/sessions/whoami", "/sessions/whoami"}},
		{"logout", "logout", scope, 204, []string{"/sessions/whoami", "/self-service/logout/browser", "/self-service/logout"}},
		{"account changed", "logout", strings.Repeat("b", 64), 403, []string{"/sessions/whoami"}},
		{"missing context", "list", "", 400, nil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var paths []string
			client := &http.Client{Transport: sessionTransport(func(r *http.Request) (*http.Response, error) {
				paths = append(paths, r.URL.Path)
				if r.Header.Get("Cookie") != "ory_kratos_session=fixture" || r.Header.Get("X-Session-Token") != "" {
					t.Fatal("credential not preserved")
				}
				status := 200
				body := ""
				h := make(http.Header)
				now := time.Now().UTC().Format(time.RFC3339)
				switch r.URL.Path {
				case "/sessions/whoami":
					body = fmt.Sprintf(`{"id":%q,"active":true,"expires_at":%q,"authenticated_at":%q,"identity":{"id":%q,"state":"active"}}`, current, time.Now().Add(time.Hour).UTC().Format(time.RFC3339), now, subject)
				case "/sessions":
					body = fmt.Sprintf(`[{"id":%q,"authenticated_at":%q,"expires_at":%q,"identity":{"id":%q}},{"id":%q,"authenticated_at":%q,"expires_at":%q,"identity":{"id":%q,"traits":{"secret":"omit"}}}]`, current, now, now, subject, other, now, now, subject)
				case "/sessions/" + other:
					status = 204
				case "/self-service/logout/browser":
					body = `{"logout_url":"https://provider.invalid/self-service/logout?token=fixture-token"}`
				case "/self-service/logout":
					if r.URL.Query().Get("token") != "fixture-token" {
						t.Fatal("invalid token")
					}
					status = 303
					h.Add("Set-Cookie", "ory_kratos_session=; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=0")
					h.Set("Location", "https://untrusted.invalid/")
				default:
					t.Fatalf("unexpected path %s", r.URL.Path)
				}
				return &http.Response{StatusCode: status, Body: io.NopCloser(strings.NewReader(body)), Header: h}, nil
			})}
			a := New(nil, "http://127.0.0.1:1", client)
			r := httptest.NewRequest("GET", "/me/sessions", nil)
			r.Header.Set("Cookie", "ory_kratos_session=fixture")
			if tc.scope != "" {
				r.Header.Set("X-Merchant-Context", tc.scope)
			}
			w := httptest.NewRecorder()
			switch tc.action {
			case "list":
				a.ListAccountSessions(w, r, httpapi.ListAccountSessionsParams{})
			case "revoke":
				a.RevokeAccountSession(w, r, uuid.MustParse(other), httpapi.RevokeAccountSessionParams{})
			case "current":
				a.RevokeAccountSession(w, r, uuid.MustParse(current), httpapi.RevokeAccountSessionParams{})
			case "logout":
				a.LogoutAccount(w, r, httpapi.LogoutAccountParams{})
			}
			if w.Code != tc.want || fmt.Sprint(paths) != fmt.Sprint(tc.paths) {
				t.Fatalf("status=%d paths=%v", w.Code, paths)
			}
			if tc.action == "list" && w.Code == 200 && (strings.Contains(w.Body.String(), "secret") || strings.Contains(w.Body.String(), current)) {
				t.Fatal("private/current session disclosed")
			}
			if tc.action == "logout" && w.Code == 204 && !strings.Contains(w.Header().Get("Set-Cookie"), "HttpOnly; Secure; SameSite=Lax; Max-Age=0") {
				t.Fatal("cookie attributes not preserved")
			}
		})
	}
}
