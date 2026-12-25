package shopping

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

type stubWriter struct {
	id      int64
	nextRev int64
	err     error
}

func (s stubWriter) CreateRequest(context.Context, uuid.UUID, uuid.UUID, string, string, int64) (RequestResult, error) {
	return RequestResult{ID: s.id, State: StateDraft, Revision: 1}, s.err
}
func (s stubWriter) CancelRequest(context.Context, uuid.UUID, int64, int64) (int64, error) {
	return s.nextRev, s.err
}

type stubReader struct {
	rows []CustomerRequestRecord
	err  error
}

func (s stubReader) ListCustomerRequests(context.Context, uuid.UUID, *int64) ([]CustomerRequestRecord, error) {
	return s.rows, s.err
}

func TestHandleListCustomerRequests(t *testing.T) {
	sub := uuid.New()
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return sub, true }

	h := NewHandler(stubReader{rows: []CustomerRequestRecord{{ID: 7, State: StateDraft, Quantity: 2}}}, allow)
	rec := httptest.NewRecorder()
	h.HandleListCustomerRequests(rec, httptest.NewRequest(http.MethodGet, "/shopping/requests?before=10", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d", rec.Code)
	}
	if rec.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("expected Cache-Control: no-store")
	}
	var body struct {
		Items []CustomerRequestRecord `json:"items"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil || len(body.Items) != 1 || body.Items[0].ID != 7 {
		t.Fatalf("unexpected body: %s err=%v", rec.Body.String(), err)
	}

	rec = httptest.NewRecorder()
	h.HandleListCustomerRequests(rec, httptest.NewRequest(http.MethodGet, "/shopping/requests?before=0", nil))
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 on invalid cursor, got %d", rec.Code)
	}

	fail := NewHandler(stubReader{err: errors.New("db down")}, allow)
	rec = httptest.NewRecorder()
	fail.HandleListCustomerRequests(rec, httptest.NewRequest(http.MethodGet, "/shopping/requests", nil))
	if rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("expected 503, got %d", rec.Code)
	}
}

func TestHandleShoppingWrites(t *testing.T) {
	sub := uuid.New()
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return sub, true }
	h := NewHandler(stubReader{}, allow).WithWriter(stubWriter{id: 21, nextRev: 2})

	rec := httptest.NewRecorder()
	h.HandleCreateRequest(rec, httptest.NewRequest(http.MethodPost, "/shopping/requests",
		strings.NewReader(`{"requestId":"b0000000-0000-4000-8000-000000000001","productUrl":"https://store.example/item/5","optionsText":"M","quantity":2}`)))
	if rec.Code != http.StatusCreated {
		t.Fatalf("expected 201, got %d %s", rec.Code, rec.Body.String())
	}

	rec = httptest.NewRecorder()
	h.HandleCreateRequest(rec, httptest.NewRequest(http.MethodPost, "/shopping/requests",
		strings.NewReader(`{"productUrl":"ftp://bad.example/item","quantity":1}`)))
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 on invalid url, got %d", rec.Code)
	}
	rec = httptest.NewRecorder()
	h.HandleCreateRequest(rec, httptest.NewRequest(http.MethodPost, "/shopping/requests",
		strings.NewReader(`{"productUrl":"https://store.example/item/5","quantity":1}`)))
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 on missing key, got %d", rec.Code)
	}

	conflict := NewHandler(stubReader{}, allow).WithWriter(stubWriter{err: ErrConflict})
	rec = httptest.NewRecorder()
	conflict.HandleCreateRequest(rec, httptest.NewRequest(http.MethodPost, "/shopping/requests",
		strings.NewReader(`{"requestId":"b0000000-0000-4000-8000-000000000001","productUrl":"https://store.example/item/5","quantity":1}`)))
	if rec.Code != http.StatusConflict {
		t.Fatalf("expected 409 on creation conflict, got %d", rec.Code)
	}
	rec = httptest.NewRecorder()
	conflict.HandleCancelRequest(rec, httptest.NewRequest(http.MethodPost, "/shopping/requests/21/cancel",
		strings.NewReader(`{"revision":1}`)), 21)
	if rec.Code != http.StatusConflict {
		t.Fatalf("expected 409 on cancel conflict, got %d", rec.Code)
	}
}

func TestCustomerRequestJSONUsesContractFieldNames(t *testing.T) {
	sub := uuid.New()
	h := NewHandler(stubReader{rows: []CustomerRequestRecord{{ID: 7, ProductURL: "https://example.com/item", State: StateDraft, Revision: 2}}}, func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return sub, true })
	rec := httptest.NewRecorder()
	h.HandleListCustomerRequests(rec, httptest.NewRequest(http.MethodGet, "/shopping/requests", nil))
	var body struct {
		Items []map[string]any `json:"items"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil || len(body.Items) != 1 {
		t.Fatalf("invalid response %s: %v", rec.Body.String(), err)
	}
	for _, key := range []string{"id", "productUrl", "optionsText", "quantity", "state", "revision", "acceptedQuoteRevision", "createdAt", "updatedAt"} {
		if _, ok := body.Items[0][key]; !ok {
			t.Errorf("missing %s in %s", key, rec.Body.String())
		}
	}
}
