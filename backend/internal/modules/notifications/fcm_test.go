package notifications

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"sync"
	"sync/atomic"
	"testing"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/notifications/internal/queries"
)

func TestFCMDeliveryOutcomes(t *testing.T) {
	for _, tc := range []struct {
		status     int
		body, want string
	}{
		{200, `{"name":"projects/test/messages/1"}`, "sent"},
		{200, `{}`, "retry"},
		{200, `{"name":"projects/test/messages/"}`, "retry"},
		{200, `<html>unavailable</html>`, "retry"},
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
				android, _ := msg["android"].(map[string]any)
				notification, _ := android["notification"].(map[string]any)
				if len(notification) != 2 || notification["tag"] != "bthwani-order-42" || notification["channel_id"] != "bthwani-foreground" {
					t.Error("unexpected Android notification options")
				}
				w.WriteHeader(tc.status)
				_, _ = w.Write([]byte(tc.body))
			}))
			defer server.Close()
			f := FCM{endpoint: server.URL, client: server.Client()}
			if got := f.send(context.Background(), "test_token_1234567890", 42); got != tc.want {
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

func TestFCMRetriesOnCanceledContextAndRedirect(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, "/other", http.StatusFound)
	}))
	defer server.Close()
	client := server.Client()
	client.CheckRedirect = func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }
	f := FCM{endpoint: server.URL, client: client}
	if got := f.send(context.Background(), "test_token_1234567890", 42); got != "retry" {
		t.Fatalf("redirect: got %s want retry", got)
	}
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if got := f.send(ctx, "test_token_1234567890", 42); got != "retry" {
		t.Fatalf("canceled: got %s want retry", got)
	}
}

func TestFCMUnknownOutcomeRetriesWithSameNotificationTag(t *testing.T) {
	var mu sync.Mutex
	var tags []string
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var body struct {
			Message struct {
				Android struct {
					Notification struct {
						Tag string `json:"tag"`
					} `json:"notification"`
				} `json:"android"`
			} `json:"message"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Error(err)
		}
		mu.Lock()
		tags = append(tags, body.Message.Android.Notification.Tag)
		first := len(tags) == 1
		mu.Unlock()
		if first {
			// The provider received the request, but its response was lost.
			conn, _, err := w.(http.Hijacker).Hijack()
			if err != nil {
				t.Error(err)
				return
			}
			_ = conn.Close()
			return
		}
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{"name":"projects/test/messages/1"}`))
	}))
	defer server.Close()
	f := FCM{endpoint: server.URL, client: server.Client()}
	if got := f.send(context.Background(), "test_token_1234567890", 42); got != "retry" {
		t.Fatalf("unknown outcome: %s", got)
	}
	if got := f.send(context.Background(), "test_token_1234567890", 42); got != "sent" {
		t.Fatalf("retry: %s", got)
	}
	if got := f.send(context.Background(), "test_token_1234567890", 43); got != "sent" {
		t.Fatalf("distinct job: %s", got)
	}
	mu.Lock()
	defer mu.Unlock()
	if len(tags) != 3 || tags[0] != "bthwani-order-42" || tags[1] != tags[0] || tags[2] != "bthwani-order-43" {
		t.Fatalf("unexpected tags: %v", tags)
	}
}

type authorizationDB struct {
	queries.DBTX
	allowed bool
	err     error
}

type authorizationRow struct {
	allowed bool
	err     error
}

func (r authorizationRow) Scan(dest ...any) error {
	if r.err != nil {
		return r.err
	}
	*dest[0].(*bool) = r.allowed
	return nil
}

func (db authorizationDB) QueryRow(context.Context, string, ...any) pgx.Row {
	return authorizationRow{allowed: db.allowed, err: db.err}
}

func TestDispatchRequiresCurrentAuthorization(t *testing.T) {
	for _, tc := range []struct {
		name    string
		allowed bool
		err     error
		want    string
	}{
		{"revoked", false, nil, "retry"},
		{"unavailable", false, errors.New("database unavailable"), "retry"},
		{"authorized", true, nil, "sent"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var calls atomic.Int32
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				calls.Add(1)
				w.WriteHeader(http.StatusOK)
				_, _ = w.Write([]byte(`{"name":"projects/test/messages/1"}`))
			}))
			defer server.Close()
			a := Notifications{queries: queries.New(authorizationDB{allowed: tc.allowed, err: tc.err})}
			f := FCM{endpoint: server.URL, client: server.Client()}
			got := a.dispatchAndroid(context.Background(), &f, queries.ClaimAndroidRow{JobID: 1, Token: "token"}, pgtype.UUID{})
			if got != tc.want || (calls.Load() == 1) != tc.allowed {
				t.Fatalf("outcome %s, calls %d", got, calls.Load())
			}
		})
	}
}
