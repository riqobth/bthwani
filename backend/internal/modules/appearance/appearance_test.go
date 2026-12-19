package appearance

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestDecodeChange(t *testing.T) {
	for _, tc := range []struct {
		app, body string
		valid     bool
	}{
		{"customer", `{"revision":"0","command":"save","value":{"accent":"#FFFFFF","personalAllowed":false,"font":"cairo"}}`, true},
		{"customer", `{"revision":"0","command":"save","value":{"accent":"#FFFFFF","personalAllowed":false,"font":"unknown"}}`, false},
		{"merchant", `{"revision":"0","command":"save","value":{"accent":"#176344","personalAllowed":true}}`, true},
		{"customer", `{"revision":"0","command":"save","value":{"accent":"#176344","personalAllowed":true}}`, false},
		{"customer", `{"revision":"1","command":"publish"}`, true},
		{"customer", `{"revision":"1","command":"restore","restoreRevision":"2"}`, true},
		{"customer", `{"revision":"01","command":"publish"}`, false},
		{"customer", `{"revision":"1","command":"restore","restoreRevision":"0"}`, false},
		{"customer", `{"revision":"1","command":"publish","value":{}}`, false},
		{"customer", `{"revision":"1","command":"save","value":{"accent":"red","personalAllowed":false}}`, false},
		{"customer", `{"revision":"1","command":"publish","command":"save"}`, false},
	} {
		_, ok := decodeChange(httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tc.body)), tc.app)
		if ok != tc.valid {
			t.Errorf("%s: got %v", tc.body, ok)
		}
	}
}

func TestAppearanceRequiresAuthorizationBeforeDatabaseAccess(t *testing.T) {
	deny := func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
		w.WriteHeader(http.StatusUnauthorized)
		return uuid.Nil, false
	}
	a := Appearance{requireSubject: deny, requireOperator: deny}
	for name, handler := range map[string]http.HandlerFunc{
		"personal read": a.GetPersonalAppearance, "personal write": a.ChangePersonalAppearance,
		"store defaults read": a.GetStoreDefaults, "store defaults write": a.ChangeStoreDefaults,
		"app read":  func(w http.ResponseWriter, r *http.Request) { a.GetOperatorApplicationAppearance(w, r, "customer") },
		"app write": func(w http.ResponseWriter, r *http.Request) { a.ChangeOperatorApplicationAppearance(w, r, "customer") },
	} {
		t.Run(name, func(t *testing.T) {
			w := httptest.NewRecorder()
			handler(w, httptest.NewRequest(http.MethodPost, "/", nil))
			if w.Code != http.StatusUnauthorized {
				t.Fatalf("got %d", w.Code)
			}
		})
	}
}
