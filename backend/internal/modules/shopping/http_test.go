package shopping

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
)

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
