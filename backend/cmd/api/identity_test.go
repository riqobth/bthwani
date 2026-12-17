package main

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestIdentityBoundaryGuards(t *testing.T) {
	a := newAPI(nil, "http://127.0.0.1:1", &http.Client{})

	for _, tc := range []struct {
		method string
		path   string
		call   func(http.ResponseWriter, *http.Request)
	}{
		{http.MethodGet, "/me", a.GetMe},
		{http.MethodPost, "/me/register", a.RegisterPerson},
		{http.MethodPost, "/me/merchant-application", a.ApplyMerchant},
		{http.MethodPost, "/me/captain-application", a.ApplyCaptain},
	} {
		w := httptest.NewRecorder()
		tc.call(w, httptest.NewRequest(tc.method, tc.path, nil))
		assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
	}
}

func TestRewriteLogoutBrowserResponse(t *testing.T) {
	req := httptest.NewRequest(http.MethodGet, "/self-service/logout/browser", nil)
	resp := &http.Response{
		StatusCode: http.StatusOK,
		Header:     make(http.Header),
		Body:       io.NopCloser(strings.NewReader(`{"logout_url":"http://127.0.0.1:60279/self-service/logout?token=tok123","logout_token":"tok123"}`)),
		Request:    req,
	}
	if err := rewriteLogoutBrowserResponse(resp); err != nil {
		t.Fatalf("rewriteLogoutBrowserResponse error: %v", err)
	}
	body, err := io.ReadAll(resp.Body)
	if err != nil {
		t.Fatalf("read rewritten body: %v", err)
	}
	var payload map[string]string
	if err := json.Unmarshal(body, &payload); err != nil {
		t.Fatalf("unmarshal rewritten body: %v", err)
	}
	if payload["logout_url"] != "/self-service/logout?token=tok123" {
		t.Fatalf("expected relative logout_url, got %q", payload["logout_url"])
	}
	if payload["logout_token"] != "tok123" {
		t.Fatalf("expected logout_token preserved, got %q", payload["logout_token"])
	}

	otherReq := httptest.NewRequest(http.MethodGet, "/self-service/login/browser", nil)
	otherBody := `{"logout_url":"http://127.0.0.1:60279/self-service/logout?token=tok123"}`
	otherResp := &http.Response{
		StatusCode: http.StatusOK,
		Header:     make(http.Header),
		Body:       io.NopCloser(strings.NewReader(otherBody)),
		Request:    otherReq,
	}
	if err := rewriteLogoutBrowserResponse(otherResp); err != nil {
		t.Fatalf("unexpected error on non-logout path: %v", err)
	}
	gotOther, _ := io.ReadAll(otherResp.Body)
	if string(gotOther) != otherBody {
		t.Fatalf("non-logout path modified: %s", gotOther)
	}
}
