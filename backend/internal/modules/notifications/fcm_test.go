package notifications

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestFCMDeliveryOutcomes(t *testing.T) {
	for _, tc := range []struct {
		status     int
		body, want string
	}{
		{200, `{"name":"projects/test/messages/1"}`, "sent"},
		{404, `{"error":{"details":[{"errorCode":"UNREGISTERED"}]}}`, "invalid"},
		{404, `{"error":{"details":[{"errorCode":"NOT_FOUND"}]}}`, "retry"},
		{429, `{}`, "retry"}, {503, `{}`, "retry"},
	} {
		t.Run(tc.want, func(t *testing.T) {
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.Method != http.MethodPost {
					t.Error("unexpected method")
				}
				var body map[string]any
				if json.NewDecoder(r.Body).Decode(&body) != nil {
					t.Error("invalid body")
				}
				msg, ok := body["message"].(map[string]any)
				if !ok || len(msg) != 3 || msg["token"] != "test_token_1234567890" {
					t.Error("unexpected payload")
				}
				w.WriteHeader(tc.status)
				_, _ = w.Write([]byte(tc.body))
			}))
			defer server.Close()
			f := FCM{endpoint: server.URL, client: server.Client()}
			if got := f.send(context.Background(), "test_token_1234567890"); got != tc.want {
				t.Fatalf("got %s want %s", got, tc.want)
			}
		})
	}
}
func TestFCMRejectsInvalidProject(t *testing.T) {
	for _, p := range []string{"", "../other", "https://example.com", "UPPERCASE"} {
		if _, err := NewFCM(context.Background(), p); err == nil {
			t.Fatalf("accepted %q", p)
		}
	}
}
