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
	"github.com/jackc/pgx/v5"
)

type stubWriter struct {
	id      int64
	nextRev int64
	err     error
}

func (s stubWriter) CreateRequestForSite(context.Context, uuid.UUID, uuid.UUID, string, string, int64, DestinationInput, int64) (RequestResult, error) {
	return RequestResult{ID: s.id, State: StateDraft, Revision: 1}, s.err
}
func (s stubWriter) AttachDestination(context.Context, uuid.UUID, int64, int64, DestinationInput) (int64, error) {
	return s.nextRev, s.err
}
func (s stubWriter) CancelRequest(context.Context, uuid.UUID, int64, int64) (int64, error) {
	return s.nextRev, s.err
}
func (s stubWriter) IssueQuote(context.Context, uuid.UUID, int64, int64, Quote) (int64, error) {
	return s.nextRev, s.err
}
func (s stubWriter) AcceptQuote(context.Context, uuid.UUID, int64, int64, int64) (int64, error) {
	return s.nextRev, s.err
}
func (s stubWriter) BeginPurchase(context.Context, uuid.UUID, int64, int64, uuid.UUID) (int64, error) {
	return s.nextRev, s.err
}
func (s stubWriter) RecordPurchaseOutcome(context.Context, uuid.UUID, int64, int64, uuid.UUID, PurchaseOutcome, *string, *string) (int64, error) {
	return s.nextRev, s.err
}
func (s stubWriter) RecordHubReceipt(context.Context, uuid.UUID, int64, int64, string) (int64, error) {
	return s.nextRev, s.err
}

type stubReader struct {
	rows []CustomerRequestRecord
	err  error
}

func TestCreateRequestRequiresApprovedSite(t *testing.T) {
	body := `{"requestId":"b0000000-0000-4000-8000-000000000001","productUrl":"https://store.example/item","quantity":1,"destination":{"kind":"saved","addressId":1,"addressRevision":"1"}}`
	if _, ok := decodeCreateRequest(httptest.NewRequest(http.MethodPost, "/shopping/requests", strings.NewReader(body))); ok {
		t.Fatal("creation without an approved site must be rejected")
	}
}

func (s stubReader) ListCustomerRequests(context.Context, uuid.UUID, *int64) ([]CustomerRequestRecord, error) {
	return s.rows, s.err
}
func (s stubReader) ListOperatorRequests(context.Context, uuid.UUID, *int64) ([]CustomerRequestRecord, error) {
	return s.rows, s.err
}
func (s stubReader) CustomerRequestByKey(context.Context, uuid.UUID, uuid.UUID) (CustomerRequestRecord, error) {
	if len(s.rows) == 0 {
		return CustomerRequestRecord{}, pgx.ErrNoRows
	}
	return s.rows[0], s.err
}
func (s stubReader) OperatorPurchase(context.Context, uuid.UUID, int64) (PurchaseRecord, error) {
	return PurchaseRecord{}, pgx.ErrNoRows
}
func (s stubReader) ListHubRequests(context.Context, uuid.UUID, *int64) ([]HubRequest, error) {
	return nil, s.err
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
		strings.NewReader(`{"requestId":"b0000000-0000-4000-8000-000000000001","siteId":1,"productUrl":"https://store.example/item/5","optionsText":"M","quantity":2,"destination":{"kind":"manual","serviceAreaId":1,"address":"Street","recipientName":"Customer"}}`)))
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
		strings.NewReader(`{"requestId":"b0000000-0000-4000-8000-000000000001","siteId":1,"productUrl":"https://store.example/item/5","quantity":1,"destination":{"kind":"saved","addressId":1,"addressRevision":"1"}}`)))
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

func TestShoppingQuoteHandlers(t *testing.T) {
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return uuid.New(), true }
	h := NewHandler(stubReader{}, allow).WithOperator(allow).WithWriter(stubWriter{nextRev: 2})
	quote := `{"revision":1,"quote":{"revision":1,"currency":"USD","productMinor":5000,"internationalShipMinor":200,"dutiesFeesMinor":0,"localDeliveryMinor":100,"expiresAt":"2030-01-01T00:00:00Z","estimatedDeliveryAt":"2030-01-05T00:00:00Z"}}`
	rec := httptest.NewRecorder()
	h.HandleQuote(rec, httptest.NewRequest(http.MethodPost, "/operator/shopping/requests/7/quote", strings.NewReader(quote)), 7, true)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"state":"quoted"`) {
		t.Fatalf("unexpected quote response %d %s", rec.Code, rec.Body.String())
	}
	rec = httptest.NewRecorder()
	h.HandleQuote(rec, httptest.NewRequest(http.MethodPost, "/shopping/requests/7/accept-quote", strings.NewReader(`{"revision":2,"quoteRevision":1}`)), 7, false)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"state":"accepted"`) {
		t.Fatalf("unexpected acceptance response %d %s", rec.Code, rec.Body.String())
	}
	rec = httptest.NewRecorder()
	h.HandleQuote(rec, httptest.NewRequest(http.MethodPost, "/", strings.NewReader(`{"revision":2,"quoteRevision":0}`)), 7, false)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected invalid quote revision, got %d", rec.Code)
	}
	h = NewHandler(stubReader{}, allow).WithOperator(allow).WithWriter(stubWriter{err: ErrConflict})
	rec = httptest.NewRecorder()
	h.HandleQuote(rec, httptest.NewRequest(http.MethodPost, "/", strings.NewReader(`{"revision":2,"quoteRevision":1}`)), 7, false)
	if rec.Code != http.StatusConflict {
		t.Fatalf("expected stale acceptance conflict, got %d", rec.Code)
	}
}

func TestShoppingDestinationValidation(t *testing.T) {
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return uuid.New(), true }
	h := NewHandler(stubReader{}, allow).WithWriter(stubWriter{nextRev: 4})
	for _, tc := range []struct {
		destination string
		status      int
	}{
		{`{"kind":"saved","addressId":1,"addressRevision":"2"}`, 200},
		{`{"kind":"manual","serviceAreaId":1,"address":"Street","recipientName":"Name","latitude":0,"longitude":-180}`, 200},
		{`{"kind":"saved","addressId":1,"addressRevision":"01"}`, 400},
		{`{"kind":"saved","addressId":1,"addressRevision":"9223372036854775808"}`, 400},
		{`{"kind":"manual","serviceAreaId":1,"address":"Street","recipientName":"Name","latitude":0}`, 400},
		{`{"kind":"manual","serviceAreaId":1,"address":"Street","recipientName":"Name","latitude":91,"longitude":0}`, 400},
		{`{"kind":"manual","serviceAreaId":1,"address":" Street","recipientName":"Name"}`, 400},
		{`{"kind":"manual","serviceAreaId":1,"address":"Street","recipientName":"Name","extra":true}`, 400},
		{`null`, 400},
	} {
		rec := httptest.NewRecorder()
		h.HandleAttachDestination(rec, httptest.NewRequest(http.MethodPost, "/", strings.NewReader(`{"revision":3,"destination":`+tc.destination+`}`)), 7)
		if rec.Code != tc.status || rec.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("%s: got %d %s", tc.destination, rec.Code, rec.Body.String())
		}
	}
}
