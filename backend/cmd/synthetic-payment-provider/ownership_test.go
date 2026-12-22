package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
)

func TestOwnershipProofLifecycle(t *testing.T) {
	s := &simulator{readToken: "read", adminToken: "admin", transfers: make(map[string]transfer)}
	h := s.handler()
	proof := ownershipProof{
		RequestID: "11111111-1111-4111-8111-111111111111", Provider: "synthetic-a",
		WalletReference: "22222222-2222-4222-8222-222222222222",
		OwnerSubject:    "33333333-3333-4333-8333-333333333333",
		ProofID:         "44444444-4444-4444-8444-444444444444",
		Status:          "pending", ExpiresAt: "2030-01-02T03:04:05Z",
	}
	send := func(method, path, token, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		if token != "" {
			r.Header.Set("Authorization", "Bearer "+token)
		}
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		return w
	}
	encode := func(p ownershipProof) string {
		b, err := json.Marshal(p)
		if err != nil {
			t.Fatal(err)
		}
		return string(b)
	}
	seed := func(p ownershipProof) *httptest.ResponseRecorder {
		return send(http.MethodPost, "/admin/ownership", "admin", encode(p))
	}
	path := "/ownership/" + proof.RequestID
	if w := send("POST", "/admin/ownership", "read", encode(proof)); w.Code != 401 {
		t.Fatal(w.Code)
	}
	if w := send("GET", path, "admin", ""); w.Code != 401 {
		t.Fatal(w.Code)
	}
	if w := send("GET", path, "read", ""); w.Code != 404 {
		t.Fatal(w.Code)
	}
	if w := seed(proof); w.Code != 200 {
		t.Fatal(w.Code, w.Body.String())
	}
	if w := seed(proof); w.Code != 200 {
		t.Fatal(w.Code)
	}
	changed := proof
	changed.OwnerSubject = "55555555-5555-4555-8555-555555555555"
	changed.Status = "verified"
	if w := seed(changed); w.Code != 409 {
		t.Fatal(w.Code)
	}
	changed = proof
	changed.RequestID = "55555555-5555-4555-8555-555555555555"
	if w := seed(changed); w.Code != 409 {
		t.Fatal(w.Code)
	}
	verified := proof
	verified.Status = "verified"
	var wg sync.WaitGroup
	for range 20 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			w := seed(verified)
			if w.Code != 200 {
				t.Errorf("concurrent replay: %d", w.Code)
			}
		}()
	}
	wg.Wait()
	failed := proof
	failed.Status = "failed"
	if w := seed(failed); w.Code != 409 {
		t.Fatal(w.Code)
	}
	w := send("GET", path, "read", "")
	var got ownershipProof
	if w.Code != 200 || w.Header().Get("Cache-Control") != "no-store" || json.Unmarshal(w.Body.Bytes(), &got) != nil || got != verified {
		t.Fatal(w.Code, w.Body.String())
	}
	for _, change := range []func(*ownershipProof){
		func(p *ownershipProof) { p.RequestID = "00000000-0000-0000-0000-000000000000" },
		func(p *ownershipProof) { p.Provider = "unknown" },
		func(p *ownershipProof) { p.WalletReference = "not-a-uuid" },
		func(p *ownershipProof) { p.OwnerSubject = "" },
		func(p *ownershipProof) { p.ProofID = "" },
		func(p *ownershipProof) { p.Status = "confirmed" },
		func(p *ownershipProof) { p.ExpiresAt = "2030-02-30T00:00:00Z" },
		func(p *ownershipProof) { p.ExpiresAt = "2030-01-02T03:04:05+24:00" },
		func(p *ownershipProof) { p.ExpiresAt = "9999-01-02T03:04:05Z" },
	} {
		invalid := proof
		change(&invalid)
		if w := seed(invalid); w.Code != 400 {
			t.Errorf("invalid proof accepted: %+v", invalid)
		}
	}
	raw := encode(proof)
	for _, invalid := range []string{
		strings.Replace(raw, `"status":"pending"`, `"status":"pending","status":"verified"`, 1),
		strings.Replace(raw, `"status":"pending"`, `"unexpected":"pending"`, 1),
		raw + `{}`, strings.Repeat(" ", 4097) + raw,
	} {
		if w := send("POST", "/admin/ownership", "admin", invalid); w.Code != 400 {
			t.Errorf("invalid JSON accepted: %d", w.Code)
		}
	}
}
