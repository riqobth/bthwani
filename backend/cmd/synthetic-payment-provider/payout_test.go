package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
)

func TestPayoutLifecycleAndRestart(t *testing.T) {
	path := filepath.Join(t.TempDir(), "payouts.json")
	lock, err := lockPayoutState(path)
	if err != nil {
		t.Fatal(err)
	}
	if other, err := lockPayoutState(path); err == nil {
		other.Close()
		t.Fatal("second process could lock payout state")
	}
	payouts, err := loadPayoutState(path)
	if err != nil {
		t.Fatal(err)
	}
	s := &simulator{readToken: "read", adminToken: "admin", payoutToken: "payout", payoutPath: path, payouts: payouts}
	fixture := payout{Provider: "synthetic-a", Reference: "11111111-1111-4111-8111-111111111111",
		WalletReference: "22222222-2222-4222-8222-222222222222", OwnerSubject: "33333333-3333-4333-8333-333333333333",
		AmountMinor: 100, Currency: "YER", Status: "pending"}
	intent := map[string]any{"provider": fixture.Provider, "reference": fixture.Reference, "walletReference": fixture.WalletReference,
		"ownerSubject": fixture.OwnerSubject, "amountMinor": fixture.AmountMinor, "currency": fixture.Currency}
	request := func(method, route, token string, body any) *httptest.ResponseRecorder {
		t.Helper()
		raw, _ := json.Marshal(body)
		r := httptest.NewRequest(method, route, strings.NewReader(string(raw)))
		r.Header.Set("Authorization", "Bearer "+token)
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		s.handler().ServeHTTP(w, r)
		return w
	}
	route := "/payouts/" + fixture.Reference
	for _, token := range []string{"read", "admin", ""} {
		if w := request("PUT", route, token, intent); w.Code != http.StatusUnauthorized {
			t.Fatalf("unauthorized PUT: %d", w.Code)
		}
	}
	if w := request("GET", route, "payout", nil); w.Code != http.StatusNotFound {
		t.Fatal(w.Code)
	}
	if w := request("PUT", route, "payout", intent); w.Code != http.StatusOK {
		t.Fatalf("create: %d %s", w.Code, w.Body.String())
	}
	changed := make(map[string]any)
	for k, v := range intent {
		changed[k] = v
	}
	changed["amountMinor"] = 101
	if w := request("PUT", route, "payout", changed); w.Code != http.StatusConflict {
		t.Fatal(w.Code)
	}
	if w := request("POST", "/admin/payouts", "payout", fixture); w.Code != http.StatusUnauthorized {
		t.Fatal(w.Code)
	}
	fixture.Status = "confirmed"
	if w := request("POST", "/admin/payouts", "admin", fixture); w.Code != http.StatusOK {
		t.Fatalf("confirm: %d %s", w.Code, w.Body.String())
	}
	fixture.Status = "failed"
	if w := request("POST", "/admin/payouts", "admin", fixture); w.Code != http.StatusConflict {
		t.Fatal(w.Code)
	}
	fixture.Status = "confirmed"
	var wg sync.WaitGroup
	for range 20 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			w := request("PUT", route, "payout", intent)
			var got payout
			if w.Code != http.StatusOK || json.Unmarshal(w.Body.Bytes(), &got) != nil || got != fixture {
				t.Errorf("replay: %d %s", w.Code, w.Body.String())
			}
		}()
	}
	wg.Wait()
	if err := lock.Close(); err != nil {
		t.Fatal(err)
	}
	reloaded, err := loadPayoutState(path)
	if err != nil || reloaded[fixture.Reference] != fixture {
		t.Fatalf("restart: %v", err)
	}
	s = &simulator{payoutToken: "payout", payoutPath: path, payouts: reloaded}
	w := request("GET", route, "payout", nil)
	var got payout
	if w.Code != http.StatusOK || json.Unmarshal(w.Body.Bytes(), &got) != nil || got != fixture {
		t.Fatalf("read after restart: %d %s", w.Code, w.Body.String())
	}
}

func TestPayoutStrictInputAndState(t *testing.T) {
	path := filepath.Join(t.TempDir(), "payouts.json")
	if err := os.WriteFile(path, []byte(`{"bad":{"status":"confirmed"}}`), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := loadPayoutState(path); err == nil {
		t.Fatal("invalid state accepted")
	}
	if _, err := loadPayoutState("relative.json"); err == nil {
		t.Fatal("relative state accepted")
	}
	for _, body := range []string{
		`{"provider":"synthetic-a","provider":"synthetic-a"}`,
		`{"provider":"synthetic-a","unexpected":1}`,
		`{}{}`, `null`,
	} {
		if _, ok := decodePayout(strings.NewReader(body), false); ok {
			t.Fatalf("invalid input accepted: %s", body)
		}
	}
}
