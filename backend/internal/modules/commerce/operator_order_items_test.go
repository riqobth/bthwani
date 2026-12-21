package commerce

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestOperatorOrderItemsAccessAndInput(t *testing.T) {
	for _, status := range []int{401, 403} {
		a := Commerce{requireOperator: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, status)
			return uuid.Nil, false
		}}
		w := httptest.NewRecorder()
		a.GetOperatorOrderItems(w, httptest.NewRequest("GET", "/operator/orders/42/items", nil), 42)
		if w.Code != status {
			t.Fatalf("expected %d got %d", status, w.Code)
		}
	}
	a := Commerce{requireOperator: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return uuid.New(), true }}
	for _, test := range []struct {
		id   int64
		path string
	}{{0, "/operator/orders/0/items"}, {9007199254740992, "/operator/orders/9007199254740992/items"}, {42, "/operator/orders/42/items?extra=1"}} {
		w := httptest.NewRecorder()
		a.GetOperatorOrderItems(w, httptest.NewRequest("GET", test.path, nil), test.id)
		if w.Code != 400 {
			t.Errorf("expected invalid input for %s, got %d", test.path, w.Code)
		}
	}
}
