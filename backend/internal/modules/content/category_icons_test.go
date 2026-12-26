package content

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/mediaimage"
)

func TestCategoryIconUploadRejectsBeforeStorage(t *testing.T) {
	allowed := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return uuid.New(), true }
	denied := func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
		w.WriteHeader(http.StatusForbidden)
		return uuid.Nil, false
	}
	for _, tc := range []struct {
		body string
		auth func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
		want int
	}{
		{`{"base64":"AA==","label":"icon","rightsReference":"source","rightsConfirmed":true}`, allowed, 400},
		{`{"base64":"AA==","label":"icon","rightsReference":"source","rightsConfirmed":false}`, allowed, 400},
		{`{"base64":"AA==","label":"icon","rightsReference":"source","rightsConfirmed":true,"extra":1}`, allowed, 400},
		{strings.Repeat("a", mediaimage.MaxIconUploadBytes*2), allowed, 400},
		{`{}`, denied, 403},
	} {
		req := httptest.NewRequest("POST", "/operator/category-icons", strings.NewReader(tc.body))
		req.Header.Set("Content-Type", "application/json")
		rec := httptest.NewRecorder()
		Content{requireOperator: tc.auth}.UploadOperatorCategoryIcon(rec, req)
		if rec.Code != tc.want {
			t.Fatalf("got %d, want %d", rec.Code, tc.want)
		}
	}
}
