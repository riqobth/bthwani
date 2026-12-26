package discovery

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
)

func TestPublishedRatingBreakdown(t *testing.T) {
	for _, tc := range []struct {
		name, body string
		status     int
	}{
		{"empty", `{"storeId":9,"count":0,"total":0,"counts":[0,0,0,0,0]}`, 200},
		{"valid", `{"storeId":9,"count":3,"total":10,"counts":[1,0,0,1,1]}`, 200},
		{"missing buckets", `{"storeId":9,"count":3,"total":10}`, 503},
		{"wrong number of buckets", `{"storeId":9,"count":3,"total":10,"counts":[1,0,0,2]}`, 503},
		{"incorrect count", `{"storeId":9,"count":4,"total":10,"counts":[1,0,0,1,1]}`, 503},
		{"incorrect weighted total", `{"storeId":9,"count":3,"total":11,"counts":[1,0,0,1,1]}`, 503},
		{"negative bucket", `{"storeId":9,"count":1,"total":1,"counts":[2,-1,0,0,0]}`, 503},
		{"unexpected private field", `{"storeId":9,"count":0,"total":0,"counts":[0,0,0,0,0],"customerId":42}`, 503},
		{"missing total", `{"storeId":9,"count":0,"counts":[0,0,0,0,0]}`, 503},
		{"null total", `{"storeId":9,"count":0,"total":null,"counts":[0,0,0,0,0]}`, 503},
		{"null bucket", `{"storeId":9,"count":0,"total":0,"counts":[0,0,null,0,0]}`, 503},
		{"wrong store", `{"storeId":8,"count":0,"total":0,"counts":[0,0,0,0,0]}`, 503},
		{"unpublished", `404`, 404},
	} {
		t.Run(tc.name, func(t *testing.T) {
			d := Discovery{queries: queries.New(discoveryReadback{json: tc.body})}
			w := httptest.NewRecorder()
			d.GetPublishedStoreRating(w, httptest.NewRequest(http.MethodGet, "/", nil), 9)
			if w.Code != tc.status {
				t.Fatalf("got %d, want %d, body %s", w.Code, tc.status, w.Body.String())
			}
		})
	}
}
