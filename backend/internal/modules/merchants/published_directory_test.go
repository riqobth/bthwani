package merchants

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
)

func TestPublishedDirectoryRequiresOperatorBeforeReading(t *testing.T) {
	for _, status := range []int{http.StatusUnauthorized, http.StatusForbidden} {
		t.Run(http.StatusText(status), func(t *testing.T) {
			// A nil query owner makes any database access before authorization fail.
			a := Merchants{requireOperator: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
				w.WriteHeader(status)
				return uuid.Nil, false
			}}
			recorder := httptest.NewRecorder()
			a.ListOperatorPublishedStores(recorder, httptest.NewRequest(http.MethodGet, "/operator/published-stores", nil))
			if recorder.Code != status {
				t.Fatalf("got %d, want %d", recorder.Code, status)
			}
		})
	}
}
