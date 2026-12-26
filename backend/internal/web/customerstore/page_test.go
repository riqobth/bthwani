package customerstore

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"testing/fstest"

	"github.com/riqobth/bthwani/backend/internal/modules/merchants"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const testShell = `<!doctype html><html><head><title>Customer &amp; Web</title></head><body><div id="root"></div></body></html>`

func TestStorePageUsesCurrentPublicationAndSafeCanonicalMetadata(t *testing.T) {
	store := merchants.PublicStorePage{ID: 42, Name: `Bread <script>" & Shop`, SearchMetadata: httpapi.StoreSearchMetadata{
		Path: "/store/42", Title: `Bread <script>" & Shop | بثواني`, Description: `تصفح منتجات وعروض Bread <script>" & Shop على بثواني.`,
		Robots: httpapi.Indexfollow, SiteName: "بثواني",
	}}
	found, failed, reads := true, false, 0
	page, err := New(fstest.MapFS{"index.html": {Data: []byte(testShell)}}, "https://customer.example", func(_ context.Context, id int64) (merchants.PublicStorePage, bool, error) {
		reads++
		if id != 42 {
			t.Fatalf("unexpected lookup %d", id)
		}
		if failed {
			return merchants.PublicStorePage{}, false, errors.New("unavailable")
		}
		return store, found, nil
	})
	if err != nil {
		t.Fatal(err)
	}
	mux := http.NewServeMux()
	mux.Handle("GET /store/{id}", page)
	request := func(method, path string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, "https://untrusted.example"+path, nil)
		r.Header.Set("X-Forwarded-Host", "untrusted.example")
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	w := request("GET", "/store/42?campaign=15")
	body := w.Body.String()
	for _, want := range []string{`content="index,follow"`, `href="https://customer.example/store/42"`,
		`<title data-bthwani-store-title="" data-default-title="Customer &amp; Web">`,
		`>Bread &lt;script&gt;&#34; &amp; Shop | بثواني</title>`,
		`Bread &lt;script&gt;&#34; &amp; Shop`, `<main><h1>`} {
		if !strings.Contains(body, want) {
			t.Errorf("missing %q in %s", want, body)
		}
	}
	if w.Code != 200 || w.Header().Get("X-Robots-Tag") != "index,follow" ||
		w.Header().Get("Cache-Control") != "no-store" || strings.Contains(body, "untrusted.example") ||
		strings.Contains(body, "campaign=15") || strings.Contains(body, "<script>") {
		t.Fatal("unsafe or incorrect public page", w.Code, w.Header(), body)
	}
	store.SearchMetadata.Robots = httpapi.Noindexfollow
	w = request("GET", "/store/42")
	if w.Code != 200 || w.Header().Get("X-Robots-Tag") != "noindex,follow" ||
		!strings.Contains(w.Body.String(), `content="noindex,follow"`) {
		t.Fatal("withdrawn search permission must prevent indexing")
	}
	w = request("HEAD", "/store/42")
	if w.Code != 200 || w.Body.Len() != 0 || w.Header().Get("X-Robots-Tag") != "noindex,follow" {
		t.Fatal("HEAD must preserve the current indexing policy")
	}
	store.SearchMetadata.Path = "//untrusted.example/store/42"
	w = request("GET", "/store/42")
	if w.Code != 503 || w.Header().Get("X-Robots-Tag") != "noindex,follow" {
		t.Fatal("invalid metadata must fail closed")
	}
	store.SearchMetadata.Path = "/store/42"
	store.SearchMetadata.Robots = "invalid"
	if w = request("GET", "/store/42"); w.Code != 503 {
		t.Fatal("invalid robots policy must fail closed")
	}
	store.SearchMetadata.Robots = httpapi.Noindexfollow
	found = false
	w = request("GET", "/store/42")
	if w.Code != 404 || !strings.Contains(w.Header().Get("X-Robots-Tag"), "noindex") ||
		strings.Contains(w.Body.String(), "Bread") {
		t.Fatal("unpublished store exposed")
	}
	failed = true
	w = request("GET", "/store/42")
	if w.Code != 503 || !strings.Contains(w.Header().Get("X-Robots-Tag"), "noindex") {
		t.Fatal("failed lookup must not grant indexing")
	}
	before := reads
	for _, id := range []string{"0", "01", "-1", "9007199254740992", "abc"} {
		if w := request("GET", "/store/"+id); w.Code != 404 {
			t.Errorf("id %q: %d", id, w.Code)
		}
	}
	if reads != before {
		t.Fatal("invalid IDs reached the store reader")
	}
}

func TestPageRequiresSafeOriginAndKnownShell(t *testing.T) {
	assets := fstest.MapFS{"index.html": {Data: []byte(testShell)}}
	read := func(context.Context, int64) (merchants.PublicStorePage, bool, error) {
		return merchants.PublicStorePage{}, false, nil
	}
	for _, origin := range []string{"", "http://customer.example", "https://user@customer.example",
		"https://customer.example/", "https://customer.example?x=1", "//customer.example"} {
		if _, err := New(assets, origin, read); err == nil {
			t.Errorf("accepted origin %q", origin)
		}
	}
	for _, origin := range []string{"https://customer.example", "http://127.0.0.1:1234", "http://customer.localhost:1234"} {
		if _, err := New(assets, origin, read); err != nil {
			t.Errorf("rejected %q: %v", origin, err)
		}
	}
	if _, err := New(fstest.MapFS{"index.html": {Data: []byte("<html></html>")}}, "https://customer.example", read); err == nil {
		t.Fatal("unsupported shell accepted")
	}
}

func TestStorePageAcceptsDifferentShellFormatting(t *testing.T) {
	shell := `<!doctype html><HTML><HEAD><TITLE class="app">Customer</TITLE><meta name="robots" content="index"><link href="/old" rel="canonical"></HEAD><BODY><section ID='root'> </section><script defer src="/entry.js"></script></BODY></HTML>`
	page, err := New(fstest.MapFS{"index.html": {Data: []byte(shell)}}, "https://customer.example",
		func(context.Context, int64) (merchants.PublicStorePage, bool, error) {
			return merchants.PublicStorePage{ID: 7, Name: "متجر", SearchMetadata: httpapi.StoreSearchMetadata{
				Path: "/store/7", Title: "متجر", Description: "وصف", Robots: httpapi.Noindexfollow, SiteName: "بثواني",
			}}, true, nil
		})
	if err != nil {
		t.Fatal(err)
	}
	mux := http.NewServeMux()
	mux.Handle("GET /store/{id}", page)
	w := httptest.NewRecorder()
	mux.ServeHTTP(w, httptest.NewRequest("GET", "/store/7", nil))
	body := w.Body.String()
	if w.Code != 200 || strings.Count(body, `name="robots"`) != 1 ||
		strings.Count(body, `rel="canonical"`) != 1 || strings.Contains(body, `href="/old"`) ||
		!strings.Contains(body, `src="/entry.js"`) || !strings.Contains(body, `<main><h1>متجر</h1>`) {
		t.Fatal("shell formatting or existing metadata changed the result", body)
	}
}

func TestStorePageConcurrentResponsesKeepTheirOwnMetadata(t *testing.T) {
	page, err := New(fstest.MapFS{"index.html": {Data: []byte(testShell)}}, "https://customer.example",
		func(_ context.Context, id int64) (merchants.PublicStorePage, bool, error) {
			return merchants.PublicStorePage{ID: id, Name: fmt.Sprint("Store ", id), SearchMetadata: httpapi.StoreSearchMetadata{
				Path: fmt.Sprint("/store/", id), Title: fmt.Sprint("Store ", id), Description: "Description",
				Robots: httpapi.Indexfollow, SiteName: "بثواني",
			}}, true, nil
		})
	if err != nil {
		t.Fatal(err)
	}
	mux := http.NewServeMux()
	mux.Handle("GET /store/{id}", page)
	var requests sync.WaitGroup
	for id := 1; id <= 30; id++ {
		requests.Add(1)
		go func() {
			defer requests.Done()
			path := fmt.Sprint("/store/", id)
			w := httptest.NewRecorder()
			mux.ServeHTTP(w, httptest.NewRequest("GET", path, nil))
			if w.Code != 200 || !strings.Contains(w.Body.String(), `href="https://customer.example`+path+`"`) {
				t.Errorf("incorrect response for %s", path)
			}
		}()
	}
	requests.Wait()
}
