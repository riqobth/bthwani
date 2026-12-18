package discovery

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestSetOrderStoreRatingAcceptsOnlyCanonicalScores(t *testing.T) {
	d := Discovery{subject: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
		// Mark requests that passed input validation without reaching storage.
		w.WriteHeader(http.StatusUnauthorized)
		return uuid.Nil, false
	}}
	for _, tc := range []struct {
		score string
		want  int
	}{
		{"1", 401}, {"2", 401}, {"3", 401}, {"4", 401}, {"5", 401},
		{"0", 400}, {"6", 400}, {"-1", 400}, {"1.0", 400}, {"1e0", 400},
		{"2147483648", 400}, {"4294967297", 400}, {"9223372036854775808", 400},
		{`"1"`, 400}, {"null", 400},
	} {
		t.Run(tc.score, func(t *testing.T) {
			req := httptest.NewRequest(http.MethodPut, "/me/order-store-ratings/1", strings.NewReader(`{"score":`+tc.score+`}`))
			req.Header.Set("Content-Type", "application/json")
			w := httptest.NewRecorder()
			d.SetOrderStoreRating(w, req, 1)
			if w.Code != tc.want {
				t.Fatalf("score %s got HTTP %d, want %d", tc.score, w.Code, tc.want)
			}
		})
	}
}
