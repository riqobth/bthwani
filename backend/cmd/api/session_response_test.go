package main

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestMinimizeBrowserSessionResponse(t *testing.T) {
	for _, tc := range []struct {
		path, body string
		keys       int
	}{
		{"/sessions/whoami", `{"id":"session","identity":{"id":"person","traits":{"email":"private"}},"devices":[{"ip_address":"private"}]}`, 2},
		{"/sessions", `[{"id":"session","identity":{"id":"person","traits":{"email":"private"}},"authenticated_at":"time","expires_at":"time","devices":[{"ip_address":"private"}]}]`, 4},
	} {
		req := httptest.NewRequest(http.MethodGet, tc.path, nil)
		response := &http.Response{StatusCode: 200, Request: req, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(tc.body))}
		if err := minimizeSessionResponse(response); err != nil {
			t.Fatal(err)
		}
		body, err := io.ReadAll(response.Body)
		if err != nil {
			t.Fatal(err)
		}
		if strings.Contains(string(body), "private") || strings.Contains(string(body), "devices") {
			t.Fatal("private fields escaped")
		}
		var row map[string]any
		if tc.path == "/sessions" {
			var rows []map[string]any
			if err = json.Unmarshal(body, &rows); err != nil {
				t.Fatal(err)
			}
			row = rows[0]
		} else if err = json.Unmarshal(body, &row); err != nil {
			t.Fatal(err)
		}
		if len(row) != tc.keys {
			t.Fatalf("unexpected fields: %v", row)
		}
		if len(row["identity"].(map[string]any)) != 1 {
			t.Fatal("identity was not minimized")
		}
	}
	req := httptest.NewRequest(http.MethodGet, "/sessions", nil)
	for _, body := range []string{"not json", strings.Repeat("x", (1<<20)+1)} {
		response := &http.Response{StatusCode: 200, Request: req, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body))}
		if minimizeSessionResponse(response) == nil {
			t.Fatal("invalid upstream response accepted")
		}
	}
}
