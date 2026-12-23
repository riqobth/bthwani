package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
)

func TestProviderAuthorizationAndTransferLifecycle(t *testing.T) {
	s := &simulator{readToken: "read", adminToken: "admin", transfers: make(map[string]transfer)}
	handler := s.handler()
	fixture := transfer{Provider: "synthetic-a", Reference: "11111111-1111-4111-8111-111111111111",
		WalletReference: "22222222-2222-4222-8222-222222222222", Status: "pending", Currency: "YER", GrossMinor: 100, FeeMinor: 3, NetMinor: 97}
	request := func(method, path, token string, body any) *httptest.ResponseRecorder {
		raw, _ := json.Marshal(body)
		r := httptest.NewRequest(method, path, strings.NewReader(string(raw)))
		if token != "" {
			r.Header.Set("Authorization", "Bearer "+token)
		}
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		return w
	}
	readPath := "/transfers/" + fixture.Provider + "/" + fixture.Reference
	if w := request(http.MethodPost, "/admin/transfers", "read", fixture); w.Code != 401 {
		t.Fatal(w.Code)
	}
	if w := request(http.MethodGet, readPath, "admin", nil); w.Code != 401 {
		t.Fatal(w.Code)
	}
	if w := request(http.MethodGet, readPath, "read", nil); w.Code != 404 {
		t.Fatal(w.Code)
	}
	if w := request(http.MethodPost, "/admin/transfers", "admin", fixture); w.Code != 200 {
		t.Fatal(w.Code)
	}
	confirmed := fixture
	confirmed.Status = "confirmed"
	if w := request(http.MethodPost, "/admin/transfers", "admin", confirmed); w.Code != 200 {
		t.Fatal(w.Code)
	}
	var wg sync.WaitGroup
	for range 20 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			w := request(http.MethodGet, readPath, "read", nil)
			var got transfer
			if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil || got != confirmed {
				t.Errorf("read: %d %s", w.Code, w.Body.String())
			}
		}()
	}
	wg.Wait()
	if w := request(http.MethodPost, "/admin/transfers", "admin", confirmed); w.Code != 200 {
		t.Fatal(w.Code)
	}
	changed := confirmed
	changed.GrossMinor++
	changed.NetMinor++
	if w := request(http.MethodPost, "/admin/transfers", "admin", changed); w.Code != 409 {
		t.Fatal(w.Code)
	}
	if w := request(http.MethodPost, "/admin/transfers", "admin", fixture); w.Code != 409 {
		t.Fatal(w.Code)
	}
	invalid := confirmed
	invalid.FeeMinor = invalid.GrossMinor
	if w := request(http.MethodPost, "/admin/transfers", "admin", invalid); w.Code != 400 {
		t.Fatal(w.Code)
	}
	if w := request(http.MethodGet, "/transfers/synthetic-a/INVALID", "read", nil); w.Code != 404 {
		t.Fatal(w.Code)
	}
}

func TestProviderBProtocolAndNilReference(t *testing.T) {
	if validID("00000000-0000-0000-0000-000000000000") {
		t.Fatal("nil accepted")
	}
	s := &simulator{readToken: "read", adminToken: "admin", transfers: make(map[string]transfer)}
	tfr := transfer{Provider: "synthetic-b", Reference: "11111111-1111-4111-8111-111111111111",
		WalletReference: "22222222-2222-4222-8222-222222222222", Status: "confirmed", Currency: "YER", GrossMinor: 100, FeeMinor: 3, NetMinor: 97}
	s.transfers[tfr.Provider+"/"+tfr.Reference] = tfr
	r := httptest.NewRequest("GET", "/v2/transactions/"+tfr.Reference, nil)
	r.Header.Set("Authorization", "Bearer read")
	w := httptest.NewRecorder()
	s.handler().ServeHTTP(w, r)
	var got struct {
		TransactionID string `json:"transactionId"`
		State         string `json:"state"`
		Amount        struct {
			Net int64 `json:"net"`
		} `json:"amount"`
	}
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil || got.TransactionID != tfr.Reference || got.State != "settled" || got.Amount.Net != 97 {
		t.Fatal(w.Body.String())
	}
}
