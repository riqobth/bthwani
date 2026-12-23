package merchants

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestAppearanceDecode(t *testing.T) {
	tests := []struct {
		body  string
		valid bool
	}{
		{`{"revision":"0","command":"save","value":{"template":"featured","accent":"#2455E6"}}`, true},
		{`{"revision":"0","command":"save","value":{"template":"featured","accent":"#2455E6","sections":["bundles","campaigns"]}}`, true},
		{`{"revision":"0","command":"save","value":{"template":"featured","accent":"#2455E6","sections":["bundles","bundles"]}}`, false},
		{`{"revision":"0","command":"save","value":{"template":"featured","accent":"#2455E6","sections":null}}`, false},

		{`{"revision":"3","command":"submit"}`, true},
		{`{"revision":"4","command":"restore","restoreRevision":"2"}`, true},
		{`{"revision":"01","command":"submit"}`, false},
		{`{"revision":"0","command":"save"}`, false},
		{`{"revision":"0","command":"save","value":{"template":"unknown","accent":"#2455E6"}}`, false},
		{`{"revision":"0","command":"save","value":{"template":"classic","accent":"red"}}`, false},
		{`{"revision":"0","command":"submit","value":{"template":"classic","accent":"#2455E6"}}`, false},
		{`{"revision":"0","command":"restore","restoreRevision":"0"}`, false},
		{`{"revision":"0","command":"submit","command":"publish"}`, false},
	}
	for _, tt := range tests {
		r := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tt.body))
		_, _, _, ok := decodeAppearance(r)
		if ok != tt.valid {
			t.Errorf("%s: valid %v, want %v", tt.body, ok, tt.valid)
		}
	}
}

func TestMerchantCannotPublishAppearance(t *testing.T) {
	a := Merchants{requireSubject: func(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) { return uuid.New(), true }}
	r := httptest.NewRequest(http.MethodPost, "/stores/1/appearance", strings.NewReader(`{"revision":"2","command":"publish"}`))
	r.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	a.ChangeMerchantStoreAppearance(w, r, 1)
	if w.Code != http.StatusForbidden {
		t.Fatalf("got %d", w.Code)
	}
}
