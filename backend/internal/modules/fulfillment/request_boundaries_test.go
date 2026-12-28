package fulfillment

import (
	"net/http/httptest"
	"strings"
	"testing"
)

func TestStaleEvaluationThreshold(t *testing.T) {
	for _, tc := range []struct {
		body, contentType string
		want              int32
		valid             bool
	}{
		{"", "", 15, true},
		{`{}`, "application/json", 15, true},
		{`{"thresholdMinutes":120}`, "application/json", 120, true},
		{`{"thresholdMinutes":121}`, "application/json", 0, false},
		{`{"thresholdMinutes":1}`, "text/plain", 0, false},
		{`{"thresholdMinutes":1,"thresholdMinutes":2}`, "application/json", 0, false},
		{strings.Repeat(" ", 257), "application/json", 0, false},
	} {
		r := httptest.NewRequest("POST", "/", strings.NewReader(tc.body))
		r.ContentLength = -1
		r.Header.Set("Content-Type", tc.contentType)
		got, valid := staleEvaluationThreshold(r)
		if got != tc.want || valid != tc.valid {
			t.Errorf("threshold for %q = %d, %v; want %d, %v", tc.body, got, valid, tc.want, tc.valid)
		}
	}
}

func TestGroupFieldsRequiresJSON(t *testing.T) {
	for _, contentType := range []string{"", "text/plain", "application/json"} {
		r := httptest.NewRequest("POST", "/", strings.NewReader(`{"requestId":"value"}`))
		r.Header.Set("Content-Type", contentType)
		w := httptest.NewRecorder()
		_, ok := groupFields(w, r, "requestId")
		if ok != (contentType == "application/json") {
			t.Errorf("content type %q accepted = %v", contentType, ok)
		}
	}
}
