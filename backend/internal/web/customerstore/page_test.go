package customerstore

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/riqobth/bthwani/backend/internal/modules/merchants"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestPublicStoreMetadataResponse(t *testing.T) {
	assets := fstest.MapFS{"index.html": {Data: []byte("<html><head><title>Customer</title></head><body><div id=\"root\"></div></body></html>")}}
	read := func(_ context.Context, id int64) (merchants.PublicStorePage, bool, error) {
		if id == 2 {
			return merchants.PublicStorePage{}, false, nil
		}
		if id == 3 {
			return merchants.PublicStorePage{}, false, errors.New("unavailable")
		}
		return merchants.PublicStorePage{ID: id, Name: "متجر", SearchMetadata: httpapi.StoreSearchMetadata{
			Path: "/store/1", Title: "متجر", Description: `وصف <خاص> "معلن"`, Robots: httpapi.Noindexfollow, SiteName: "بثواني",
		}}, true, nil
	}
	page, err := New(assets, "https://customer.example", read)
	if err != nil {
		t.Fatal(err)
	}
	mux := http.NewServeMux()
	mux.Handle("GET /store/{id}", page)
	for _, tc := range []struct {
		path   string
		status int
	}{{"/store/1", 200}, {"/store/2", 404}, {"/store/3", 503}} {
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, httptest.NewRequest("GET", tc.path, nil))
		if w.Code != tc.status || w.Header().Get("X-Robots-Tag") != "noindex,follow" {
			t.Fatalf("%s: %d %v", tc.path, w.Code, w.Header())
		}
		if tc.status == 200 {
			body := w.Body.String()
			if !strings.Contains(body, `content="وصف &lt;خاص&gt; &#34;معلن&#34;"`) || !strings.Contains(body, `href="https://customer.example/store/1"`) || strings.Contains(body, "<خاص>") {
				t.Fatalf("unsafe or missing metadata: %s", body)
			}
		}
	}
}
