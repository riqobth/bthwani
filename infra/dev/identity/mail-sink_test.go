package main

import (
	"net"
	"net/http"
	"net/http/httptest"
	"net/smtp"
	"strings"
	"testing"
	"time"
)

func TestSyntheticDeliveryOnly(t *testing.T) {
	b := &inbox{messages: make(map[string]message), token: "test-token"}
	server, client := net.Pipe()
	go b.serveSMTP(server)
	c, err := smtp.NewClient(client, "synthetic-local")
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	if err := c.Mail("no-reply@example.invalid"); err != nil {
		t.Fatal(err)
	}
	if err := c.Rcpt("person@example.com"); err == nil {
		t.Fatal("external recipient accepted")
	}
	if err := c.Rcpt("person@example.invalid"); err != nil {
		t.Fatal(err)
	}
	data, err := c.Data()
	if err != nil {
		t.Fatal(err)
	}
	if _, err := data.Write([]byte("Subject: synthetic\r\n\r\nCode 123456\r\n")); err != nil {
		t.Fatal(err)
	}
	if err := data.Close(); err != nil {
		t.Fatal(err)
	}
	if err := c.Quit(); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		url    string
		status int
	}{
		{"/messages?to=person%40example.invalid", http.StatusOK},
		{"/messages?to=person%40example.com", http.StatusBadRequest},
		{"/messages?to=missing%40example.invalid", http.StatusNotFound},
		{"/messages?to=person%40example.invalid&to=other%40example.invalid", http.StatusBadRequest},
	} {
		w := httptest.NewRecorder()
		r := httptest.NewRequest("GET", tc.url, nil)
		r.Host = "127.0.0.1:60283"
		r.Header.Set("Authorization", "Bearer test-token")
		b.ServeHTTP(w, r)
		if w.Code != tc.status || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatalf("%s: %d", tc.url, w.Code)
		}
		if tc.status == http.StatusOK && !strings.Contains(w.Body.String(), "123456") {
			t.Fatal("missing message")
		}
	}
	b.messages["person@example.invalid"] = message{body: "expired", at: time.Now().Add(-11 * time.Minute)}
	w := httptest.NewRecorder()
	r := httptest.NewRequest("GET", "/messages?to=person%40example.invalid", nil)
	r.Host = "127.0.0.1:60283"
	r.Header.Set("Authorization", "Bearer test-token")
	b.ServeHTTP(w, r)
	if w.Code != http.StatusNotFound {
		t.Fatal("expired message exposed")
	}
	for _, host := range []string{"evil.invalid", "localhost:60283", "example.invalid:60283"} {
		r := httptest.NewRequest("GET", "/messages?to=person%40example.invalid", nil)
		r.Host = host
		r.Header.Set("Authorization", "Bearer test-token")
		w := httptest.NewRecorder()
		b.ServeHTTP(w, r)
		if w.Code != http.StatusForbidden {
			t.Fatalf("unexpected host %s accepted", host)
		}
	}
	for _, auth := range []string{"", "Bearer wrong"} {
		r := httptest.NewRequest("GET", "/messages?to=person%40example.invalid", nil)
		r.Host = "127.0.0.1:60283"
		r.Header.Set("Authorization", auth)
		w := httptest.NewRecorder()
		b.ServeHTTP(w, r)
		if w.Code != http.StatusUnauthorized {
			t.Fatal("unauthorized inbox access")
		}
	}
	r = httptest.NewRequest("GET", "/messages?to=person%40example.invalid", nil)
	r.Host = "127.0.0.1:60283"
	r.Header.Set("Authorization", "Bearer test-token")
	r.Header.Set("Origin", "http://evil.invalid")
	w = httptest.NewRecorder()
	b.ServeHTTP(w, r)
	if w.Code != http.StatusForbidden {
		t.Fatal("cross-origin inbox access")
	}
}
