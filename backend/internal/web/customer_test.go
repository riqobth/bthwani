package web

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"testing/fstest"
)

func TestCustomerAssets(t *testing.T) {
	assets := fstest.MapFS{
		"index.html":      {Data: []byte("<html></html>")},
		"_expo/app.js":    {Data: []byte("app")},
		"assets/file.txt": {Data: []byte("asset")},
	}
	mux := http.NewServeMux()
	if err := RegisterCustomer(mux, assets, "", nil); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		path   string
		status int
		body   string
	}{
		{"/", 200, "<html></html>"},
		{"/_expo/app.js", 200, "app"},
		{"/assets/file.txt", 200, "asset"},
		{"/assets/missing", 404, ""},
		{"/assets/../index.html", 307, ""},
	} {
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, httptest.NewRequest("GET", tc.path, nil))
		if w.Code != tc.status || (tc.body != "" && w.Body.String() != tc.body) {
			t.Errorf("%s: %d %q", tc.path, w.Code, w.Body.String())
		}
		if tc.status == 200 && (w.Header().Get("Cache-Control") != "no-store" || w.Header().Get("X-Content-Type-Options") != "nosniff") {
			t.Errorf("%s: headers %v", tc.path, w.Header())
		}
	}
	if err := RegisterCustomer(http.NewServeMux(), fstest.MapFS{}, "", nil); err == nil {
		t.Fatal("missing index accepted")
	}
}
