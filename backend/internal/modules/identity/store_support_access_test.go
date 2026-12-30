package identity

import (
	"errors"
	"net/http/httptest"
	"testing"
)

func TestStoreSupportFenceHeaders(t *testing.T) {
	for _, tc := range []struct {
		raw    string
		fenced bool
	}{{"400", true}, {"403", true}, {"404", true}, {"409", true}, {"503", false}, {`{"id":1}`, false}, {"", false}} {
		w := httptest.NewRecorder()
		markStoreSupportFence(w, []byte(tc.raw))
		if got := w.Header().Get("X-Store-Support-Request-Fenced") == "true"; got != tc.fenced {
			t.Errorf("%q fenced=%v", tc.raw, got)
		}
	}
}
func TestStoreSupportResponseRejectsInvalidData(t *testing.T) {
	for _, tc := range []struct {
		raw    string
		err    error
		status int
	}{{"403", nil, 403}, {"409", nil, 409}, {"{}", nil, 503}, {`{"id":1,"unexpected":true}`, nil, 503}, {"", errors.New("unavailable"), 503}} {
		w := httptest.NewRecorder()
		writeStoreSupport(w, []byte(tc.raw), tc.err, func(v struct {
			ID int `json:"id"`
		}) bool {
			return v.ID > 0
		})
		if w.Code != tc.status || w.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("%q status %d", tc.raw, w.Code)
		}
	}
}
