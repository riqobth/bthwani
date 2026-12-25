package shopping

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestHubReceiptHTTP(t *testing.T) {
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return uuid.New(), true }
	h := NewHandler(stubReader{}, allow).WithOperator(allow).WithWriter(stubWriter{nextRev: 7})
	for _, tc := range []struct {
		body   string
		status int
	}{
		{`{"revision":6,"conditionNote":"sealed"}`, 200},
		{`{"revision":6,"conditionNote":""}`, 400},
		{`{"revision":6,"conditionNote":"a\nb"}`, 400},
		{`{"revision":6,"conditionNote":"sealed","extra":true}`, 400},
		{`{"revision":6,"revision":7,"conditionNote":"sealed"}`, 400},
		{`{"revision":6.5,"conditionNote":"sealed"}`, 400},
	} {
		w := httptest.NewRecorder()
		h.HandleHubReceipt(w, httptest.NewRequest("POST", "/", strings.NewReader(tc.body)), 9)
		if w.Code != tc.status || w.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("%s: %d %s", tc.body, w.Code, w.Body.String())
		}
	}
	h.WithWriter(stubWriter{err: ErrConflict})
	w := httptest.NewRecorder()
	h.HandleHubReceipt(w, httptest.NewRequest("POST", "/", strings.NewReader(`{"revision":6,"conditionNote":"sealed"}`)), 9)
	if w.Code != 409 {
		t.Fatalf("conflict: %d", w.Code)
	}
}

func TestHubQueueRejectsAmbiguousCursor(t *testing.T) {
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return uuid.New(), true }
	h := NewHandler(stubReader{}, allow).WithOperator(allow)
	for _, query := range []string{"?before=01", "?before=1&before=2", "?before=9007199254740992", "?other=1"} {
		w := httptest.NewRecorder()
		h.HandleHubRequests(w, httptest.NewRequest("GET", "/"+query, nil))
		if w.Code != 400 {
			t.Errorf("%s: %d", query, w.Code)
		}
	}
}
