package bootstrap

import (
	"context"
	"net"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/riqobth/bthwani/backend/internal/transport/browser"
)

func TestRequestBoundary(t *testing.T) {
	const host = "127.0.0.1:1234"
	called := false
	next := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		called = true
		if _, ok := r.Context().Deadline(); !ok {
			t.Error("request has no deadline")
		}
		w.WriteHeader(204)
	})
	handler := newRequestHandler(next, host, browser.Origins{Local: "http://" + host})
	for _, tc := range []struct {
		host, origin string
		status       int
	}{
		{host, "http://" + host, 204},
		{host, "http://untrusted", 403},
		{"untrusted", "http://" + host, 403},
	} {
		called = false
		r := httptest.NewRequest("POST", "/", nil)
		r.Host = tc.host
		r.Header.Set("Origin", tc.origin)
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		if w.Code != tc.status || called != (tc.status == 204) {
			t.Errorf("%+v: status %d, called %v", tc, w.Code, called)
		}
	}
}

func TestServeUntilStopped(t *testing.T) {
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() {
		done <- serveUntilStopped(&http.Server{Handler: http.NotFoundHandler()}, listener, ctx, time.Second)
	}()
	cancel()
	select {
	case err := <-done:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("server did not stop")
	}
}
