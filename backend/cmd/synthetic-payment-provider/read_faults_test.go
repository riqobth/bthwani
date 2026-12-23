package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestSyntheticReadFaultPreservesOriginalTransfer(t *testing.T) {
	fixture := transfer{Provider: "synthetic-a", Reference: "11111111-1111-4111-8111-111111111111",
		WalletReference: "22222222-2222-4222-8222-222222222222", Status: "confirmed", Currency: "YER", GrossMinor: 100, FeeMinor: 3, NetMinor: 97}
	key := fixture.Provider + "/" + fixture.Reference
	s := &simulator{readToken: "read", adminToken: "admin", transfers: map[string]transfer{key: fixture}}
	handler := s.handler()
	request := func(method, path, token, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		return w
	}
	raw, _ := json.Marshal(readFault{Provider: fixture.Provider, Reference: fixture.Reference, Unavailable: true})
	if w := request(http.MethodPost, "/admin/read-faults", "read", string(raw)); w.Code != 401 {
		t.Fatal(w.Code)
	}
	if w := request(http.MethodPost, "/admin/read-faults", "admin", string(raw)); w.Code != 200 {
		t.Fatal(w.Code)
	}
	if w := request(http.MethodPost, "/admin/read-faults", "admin", string(raw)); w.Code != 409 {
		t.Fatal(w.Code)
	}
	path := "/transfers/" + key
	if w := request(http.MethodGet, path, "admin", ""); w.Code != 401 {
		t.Fatal(w.Code)
	}
	if w := request(http.MethodGet, path, "read", ""); w.Code != 503 {
		t.Fatal(w.Code)
	}
	w := request(http.MethodGet, path, "read", "")
	var got transfer
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil || got != fixture {
		t.Fatalf("recovery %d %s", w.Code, w.Body.String())
	}
	raw, _ = json.Marshal(readFault{Provider: fixture.Provider, Reference: fixture.Reference, DelayMillis: 2001})
	if w := request(http.MethodPost, "/admin/read-faults", "admin", string(raw)); w.Code != 400 {
		t.Fatal(w.Code)
	}
	raw, _ = json.Marshal(readFault{Provider: fixture.Provider, Reference: fixture.Reference, DelayMillis: 20})
	if w := request(http.MethodPost, "/admin/read-faults", "admin", string(raw)); w.Code != 200 {
		t.Fatal(w.Code)
	}
	start := time.Now()
	if w := request(http.MethodGet, path, "read", ""); w.Code != 200 || time.Since(start) < 20*time.Millisecond {
		t.Fatal("delayed read did not return the original transfer")
	}
}
