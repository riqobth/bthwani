package shopping

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

type siteStoreSpy struct {
	calls        []string
	subject, key uuid.UUID
	id, revision int64
	name, domain string
	active       bool
	data         []byte
	err          error
}

func (s *siteStoreSpy) ListPublicSites(context.Context) ([]byte, error) {
	s.calls = append(s.calls, "public")
	return s.data, s.err
}
func (s *siteStoreSpy) ListOperatorSites(_ context.Context, subject uuid.UUID) ([]byte, error) {
	s.calls = append(s.calls, "operator")
	s.subject = subject
	return s.data, s.err
}
func (s *siteStoreSpy) CreateSite(_ context.Context, subject, key uuid.UUID, name, domain string, active bool) ([]byte, error) {
	s.calls = append(s.calls, "create")
	s.subject, s.key, s.name, s.domain, s.active = subject, key, name, domain, active
	return s.data, s.err
}
func (s *siteStoreSpy) UpdateSite(_ context.Context, subject uuid.UUID, id, revision int64, name, domain string, active bool) ([]byte, error) {
	s.calls = append(s.calls, "update")
	s.subject, s.id, s.revision, s.name, s.domain, s.active = subject, id, revision, name, domain, active
	return s.data, s.err
}

func TestSiteCommandsKeepCreationAndRevisionSeparate(t *testing.T) {
	subject := uuid.MustParse("11111111-1111-4111-8111-111111111111")
	key := uuid.MustParse("22222222-2222-4222-8222-222222222222")
	store := &siteStoreSpy{data: []byte(`{"id":7}`)}
	app := Shopping{handler: &Handler{sites: store, requireOperator: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return subject, true
	}}}
	create := `{"name":"Store","domain":"example.com","active":true,"requestId":"` + key.String() + `"}`
	update := `{"name":"Store","domain":"example.com","active":false,"revision":"3"}`
	request := func(body string, id *int64) *httptest.ResponseRecorder {
		rec := httptest.NewRecorder()
		method := http.MethodPost
		if id != nil {
			method = http.MethodPut
		}
		req := httptest.NewRequest(method, "/", strings.NewReader(body))
		if id == nil {
			app.CreateOperatorShoppingSite(rec, req)
		} else {
			app.UpdateOperatorShoppingSite(rec, req, *id)
		}
		return rec
	}
	if r := request(create, nil); r.Code != 200 || len(store.calls) != 1 || store.calls[0] != "create" ||
		store.subject != subject || store.key != key || store.name != "Store" || !store.active {
		t.Fatalf("creation: status %d, calls %v, store %+v", r.Code, store.calls, store)
	}
	id := int64(7)
	if r := request(update, &id); r.Code != 200 || len(store.calls) != 2 || store.calls[1] != "update" ||
		store.subject != subject || store.id != id || store.revision != 3 || store.active {
		t.Fatalf("update: status %d, calls %v, store %+v", r.Code, store.calls, store)
	}
	zero := int64(0)
	for _, tc := range []struct {
		body string
		id   *int64
	}{
		{create, &zero}, {update, &zero}, {create, &id},
		{`{"name":"Store","domain":"example.com","active":true,"revision":"03"}`, &id},
		{`{"name":"Store","domain":"example.com","active":true,"revision":"0"}`, &id},
		{`{"name":"Store","domain":"example.com","active":true,"requestId":"00000000-0000-0000-0000-000000000000"}`, nil},
	} {
		if r := request(tc.body, tc.id); r.Code != 400 || len(store.calls) != 2 {
			t.Fatalf("invalid command: status %d, calls %v", r.Code, store.calls)
		}
	}
}

func TestSiteReadsAndFailuresRespectAuthorization(t *testing.T) {
	store := &siteStoreSpy{data: []byte(`[]`)}
	app := Shopping{handler: &Handler{sites: store, requireOperator: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
		w.WriteHeader(http.StatusForbidden)
		return uuid.Nil, false
	}}}
	req := httptest.NewRequest(http.MethodGet, "/", nil)
	public := httptest.NewRecorder()
	app.ListShoppingSites(public, req)
	if public.Code != 200 || public.Header().Get("Cache-Control") != "no-store" || len(store.calls) != 1 || store.calls[0] != "public" {
		t.Fatalf("public read: %d %v", public.Code, store.calls)
	}
	operator := httptest.NewRecorder()
	app.ListOperatorShoppingSites(operator, req)
	if operator.Code != 403 || len(store.calls) != 1 {
		t.Fatalf("denied read: %d %v", operator.Code, store.calls)
	}
	for _, tc := range []struct {
		write func(http.ResponseWriter, *http.Request)
		body  string
	}{
		{app.CreateOperatorShoppingSite, `{"name":"Store","domain":"example.com","active":true,"requestId":"22222222-2222-4222-8222-222222222222"}`},
		{func(w http.ResponseWriter, r *http.Request) { app.UpdateOperatorShoppingSite(w, r, 1) },
			`{"name":"Store","domain":"example.com","active":true,"revision":"1"}`},
	} {
		denied := httptest.NewRecorder()
		tc.write(denied, httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tc.body)))
		if denied.Code != 403 || len(store.calls) != 1 {
			t.Fatalf("denied write: %d %v", denied.Code, store.calls)
		}
	}
	for _, tc := range []struct {
		data   []byte
		err    error
		status int
	}{
		{nil, nil, 403}, {[]byte("409"), nil, 409}, {nil, errors.New("offline"), 503},
	} {
		rec := httptest.NewRecorder()
		writeSites(rec, tc.data, tc.err)
		if rec.Code != tc.status {
			t.Fatalf("response status %d, want %d", rec.Code, tc.status)
		}
	}
}
