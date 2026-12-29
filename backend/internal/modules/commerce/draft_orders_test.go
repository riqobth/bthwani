package commerce

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	openapi_types "github.com/oapi-codegen/runtime/types"
)

func TestDraftOrdersValidation(t *testing.T) {
	actor := uuid.New()
	handler := Commerce{
		requireLinkedSubject: func(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
			return actor, true
		},
	}

	t.Run("create rejects invalid payloads", func(t *testing.T) {
		for _, tc := range []struct {
			id   int64
			body string
		}{
			{0, `{"items":[{"itemId":1,"quantity":1}]}`},
			{1, `{"items":[]}`},
			{1, `{"items":[{"itemId":1,"quantity":1},{"itemId":1,"quantity":2}]}`},
			{1, `{"items":[{"itemId":1,"quantity":100}]}`},
			{1, `{"items":[{"itemId":1,"quantity":1}],"ttlHours":200}`},
			{1, `{"items":[{"itemId":1,"quantity":1}],"note":"bad\nnote"}`},
		} {
			rec := httptest.NewRecorder()
			req := httptest.NewRequest(http.MethodPost, "/stores/1/draft-orders", strings.NewReader(tc.body))
			req.Header.Set("Content-Type", "application/json")
			handler.CreateStoreDraftOrder(rec, req, tc.id)
			if rec.Code != 400 {
				t.Fatalf("expected 400 for %+v, got %d", tc, rec.Code)
			}
		}
	})

	t.Run("get rejects nil token", func(t *testing.T) {
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/draft-orders/00000000-0000-0000-0000-000000000000", nil)
		handler.GetDraftOrderByToken(rec, req, openapi_types.UUID(uuid.Nil))
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})

}
