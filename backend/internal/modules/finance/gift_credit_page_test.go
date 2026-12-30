package finance

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
)

func TestGiftCreditPageRejectsInvalidQuery(t *testing.T) {
	f := Finance{requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.New(), true
	}}
	for _, query := range []string{"beforeId=%ZZ", "beforeId=1&beforeId=2", "beforeId=0", "beforeId=01", "other=1"} {
		t.Run(query, func(t *testing.T) {
			request := httptest.NewRequest(http.MethodGet, "/finance/gift-credits", nil)
			request.URL.RawQuery = query
			response := httptest.NewRecorder()
			f.ReadMyGiftCredits(response, request)
			if response.Code != http.StatusBadRequest {
				t.Fatalf("got %d, want 400", response.Code)
			}
		})
	}
}
