package services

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
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type testDB struct {
	calls  int
	query  string
	args   []any
	result []byte
	err    error
}

func (db *testDB) QueryRow(_ context.Context, query string, args ...any) pgx.Row {
	db.calls++
	db.query, db.args = query, args
	return testRow{db}
}

type testRow struct{ db *testDB }

func (r testRow) Scan(dest ...any) error {
	if r.db.err != nil {
		return r.db.err
	}
	*dest[0].(*[]byte) = r.db.result
	return nil
}

func authorized(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
	return uuid.MustParse("12345678-1234-4234-8234-123456789abc"), true
}
func denied(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
	w.WriteHeader(403)
	return uuid.Nil, false
}
func requestBody(body string) *http.Request {
	r := httptest.NewRequest("POST", "/service-requests", strings.NewReader(body))
	r.Header.Set("Content-Type", "application/json")
	// Existing adapter tests exercise the current projection.
	r.Header.Set(serviceProjectionHeader, "2")
	return r
}

func TestServiceRequestValidationAndOwnership(t *testing.T) {
	const base = `"requestId":"12345678-1234-4234-8234-123456789abc","policyCode":"test_service","policyRevision":1,"description":"وصف"`
	tests := []struct {
		name, body string
		status     int
		calls      int
	}{
		{"no locations", "{" + base + "}", 200, 1},
		{"complete locations", "{" + base + `,"pickupAddress":"أ","pickupLatitude":0,"pickupLongitude":0,"dropoffAddress":"ب","dropoffLatitude":90,"dropoffLongitude":180}`, 200, 1},
		{"partial locations", "{" + base + `,"pickupAddress":"أ","pickupLatitude":0}`, 400, 0},
		{"out of range", "{" + base + `,"pickupAddress":"أ","pickupLatitude":91,"pickupLongitude":0,"dropoffAddress":"ب","dropoffLatitude":0,"dropoffLongitude":0}`, 400, 0},
		{"duplicate key", "{" + base + `,"policyRevision":2}`, 400, 0},
		{"unknown field", "{" + base + `,"customerPersonId":4}`, 400, 0},
		{"invalid id", `{"requestId":"00000000-0000-0000-0000-000000000000","policyCode":"test_service","policyRevision":1,"description":"وصف"}`, 400, 0},
		{"invalid revision", `{"requestId":"12345678-1234-4234-8234-123456789abc","policyCode":"test_service","policyRevision":0,"description":"وصف"}`, 400, 0},
		{"malformed Unicode", `{"requestId":"12345678-1234-4234-8234-123456789abc","policyCode":"test_service","policyRevision":1,"description":"\ud800"}`, 400, 0},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			db := &testDB{result: []byte(`{"id":1}`)}
			a := New(db, authorized, denied)
			w := httptest.NewRecorder()
			a.CreateCustomerServiceRequest(w, requestBody(tt.body), httpapi.CreateCustomerServiceRequestParams{})
			if w.Code != tt.status || db.calls != tt.calls {
				t.Fatalf("status=%d calls=%d", w.Code, db.calls)
			}
			if tt.calls > 0 && (!strings.Contains(db.query, "create_service_request") || len(db.args) != 11) {
				t.Fatalf("unexpected query %q args %d", db.query, len(db.args))
			}
		})
	}
	db := &testDB{result: []byte(`{}`)}
	a := New(db, authorized, denied)
	w := httptest.NewRecorder()
	a.QuoteOperatorServiceRequest(w, requestBody(`{}`), 1, httpapi.QuoteOperatorServiceRequestParams{})
	if w.Code != 403 || db.calls != 0 {
		t.Fatal("operator authorization must precede work")
	}
}

func TestPolicyQuoteAndDocumentBoundaries(t *testing.T) {
	db := &testDB{result: []byte(`{"revision":1}`)}
	a := New(db, authorized, authorized)
	policy := `{"code":"test_service","revision":0,"name":"خدمة","active":false,"requiresLocations":true,"requiredDocumentKinds":["permit"],"quoteTerms":"شروط العرض","cancellationTerms":"شروط الإلغاء"}`
	w := httptest.NewRecorder()
	a.SaveOperatorServicePolicy(w, requestBody(policy))
	if w.Code != 200 || db.calls != 1 || !strings.Contains(db.query, "save_service_policy") {
		t.Fatalf("policy: %d", w.Code)
	}
	w = httptest.NewRecorder()
	a.SaveOperatorServicePolicy(w, requestBody(strings.Replace(policy, `["permit"]`, `["permit","permit"]`, 1)))
	if w.Code != 400 || db.calls != 1 {
		t.Fatal("duplicate kinds must not reach storage")
	}
	quote := `{"revision":1,"requestId":"12345678-1234-4234-8234-123456789abc","amountMinor":0,"currency":"YER","scope":"نطاق","expiresAt":"2027-01-01T00:00:00Z"}`
	w = httptest.NewRecorder()
	a.QuoteOperatorServiceRequest(w, requestBody(quote), 1, httpapi.QuoteOperatorServiceRequestParams{})
	if w.Code != 200 || db.calls != 2 {
		t.Fatalf("quote: %d", w.Code)
	}
	w = httptest.NewRecorder()
	a.QuoteOperatorServiceRequest(w, requestBody(strings.Replace(quote, `"amountMinor":0`, `"amountMinor":-1`, 1)), 1, httpapi.QuoteOperatorServiceRequestParams{})
	if w.Code != 400 || db.calls != 2 {
		t.Fatal("negative quote must not reach storage")
	}
	doc := `{"revision":1,"requestId":"12345678-1234-4234-8234-123456789abc","kind":"permit","base64":"JVBERi0xLjcgc3ludGhldGljICUlRU9G"}`
	w = httptest.NewRecorder()
	a.UploadCustomerServiceDocument(w, requestBody(doc), 1, httpapi.UploadCustomerServiceDocumentParams{})
	if w.Code != 200 || db.calls != 3 {
		t.Fatalf("document: %d", w.Code)
	}
	w = httptest.NewRecorder()
	a.UploadCustomerServiceDocument(w, requestBody(strings.Replace(doc, "JVBERi0xLjcgc3ludGhldGljICUlRU9G", "YQ==", 1)), 1, httpapi.UploadCustomerServiceDocumentParams{})
	if w.Code != 400 || db.calls != 3 {
		t.Fatal("invalid PDF must not reach storage")
	}
}

func TestServicePolicyPagination(t *testing.T) {
	tests := []struct {
		query  string
		status int
		after  any
	}{
		{"", 200, nil},
		{"?after=service_42", 200, "service_42"},
		{"?after=", 400, nil},
		{"?after=Bad", 400, nil},
		{"?after=ab&after=cd", 400, nil},
		{"?after=ab&other=cd", 400, nil},
	}
	for _, tt := range tests {
		t.Run(tt.query, func(t *testing.T) {
			db := &testDB{result: []byte(`{"items":[],"more":false}`)}
			a := New(db, authorized, authorized)
			w := httptest.NewRecorder()
			r := httptest.NewRequest("GET", "/logistics/service-policies"+tt.query, nil)
			a.ListCustomerServicePolicies(w, r, httpapi.ListCustomerServicePoliciesParams{})
			if w.Code != tt.status {
				t.Fatalf("status=%d want=%d", w.Code, tt.status)
			}
			if tt.status == 200 && (db.calls != 1 || db.query != "SELECT logistics.list_service_policies($1::uuid,$2::boolean,$3::text)" ||
				len(db.args) != 3 || db.args[1] != false || db.args[2] != tt.after) {
				t.Fatalf("unexpected query=%q args=%v", db.query, db.args)
			}
			if tt.status != 200 && db.calls != 0 {
				t.Fatal("invalid cursor reached storage")
			}
		})
	}
	db := &testDB{result: []byte(`{"items":[],"more":false}`)}
	a := New(db, authorized, denied)
	w := httptest.NewRecorder()
	a.ListOperatorServicePolicies(w, httptest.NewRequest("GET", "/operator/logistics/service-policies", nil), httpapi.ListOperatorServicePoliciesParams{})
	if w.Code != 403 || db.calls != 0 {
		t.Fatal("operator authorization must precede policy read")
	}
}

func TestServiceOutcomesAndPrivateDocuments(t *testing.T) {
	db := &testDB{}
	a := New(db, authorized, authorized)
	w := httptest.NewRecorder()
	a.GetCustomerServiceRequest(w, requestBody(""), 1, httpapi.GetCustomerServiceRequestParams{})
	if w.Code != 404 {
		t.Fatalf("missing request: %d", w.Code)
	}
	for _, tt := range []struct {
		err    error
		status int
	}{
		{&pgconn.PgError{Code: "22023"}, 400}, {&pgconn.PgError{Code: "23505"}, 409},
		{&pgconn.PgError{Code: "40001"}, 409}, {&pgconn.PgError{Code: "P0429"}, 429},
		{errors.New("unavailable"), 503},
	} {
		db.err = tt.err
		w = httptest.NewRecorder()
		a.AcceptCustomerServiceQuote(w, requestBody(`{"revision":1}`), 1, httpapi.AcceptCustomerServiceQuoteParams{})
		if w.Code != tt.status {
			t.Fatalf("error %v: %d", tt.err, w.Code)
		}
	}
	db.err = nil
	db.result = []byte("%PDF-1.7 synthetic %%EOF")
	w = httptest.NewRecorder()
	a.ReadCustomerServiceDocument(w, requestBody(""), 1, 2)
	if w.Code != 200 || w.Header().Get("Content-Type") != "application/pdf" || w.Header().Get("Cache-Control") != "no-store" || db.args[3] != false {
		t.Fatal("customer document must use customer scope and private download")
	}
	if db.query != "SELECT logistics.read_service_document($1::uuid,$2::bigint,$3::bigint,$4::boolean)" || len(db.args) != 4 || db.args[0] != subjectID(uuid.MustParse("12345678-1234-4234-8234-123456789abc")) {
		t.Fatal("private document query must carry the authenticated subject and explicit view")
	}
	w = httptest.NewRecorder()
	a.ReadOperatorServiceDocument(w, requestBody(""), 1, 2)
	if w.Code != 200 || db.args[3] != true {
		t.Fatal("operator document must use operator scope")
	}
	db.result = []byte("malformed")
	w = httptest.NewRecorder()
	a.ReadOperatorServiceDocument(w, requestBody(""), 1, 2)
	if w.Code != 503 {
		t.Fatal("malformed private document must fail closed")
	}
	db.result = []byte("invalid json")
	w = httptest.NewRecorder()
	a.GetOperatorServiceRequest(w, requestBody(""), 1, httpapi.GetOperatorServiceRequestParams{})
	if w.Code != 503 || json.Valid(w.Body.Bytes()) == false {
		t.Fatal("invalid stored response must fail closed")
	}
}

func TestRecoverServiceRequestByCustomerKey(t *testing.T) {
	db := &testDB{result: []byte(`{"id":1}`)}
	a := New(db, authorized, denied)
	w := httptest.NewRecorder()
	requestID := uuid.MustParse("12345678-1234-4234-8234-123456789abc")
	a.GetCustomerServiceRequestByRequestId(w, requestBody(""), requestID, httpapi.GetCustomerServiceRequestByRequestIdParams{})
	if w.Code != 200 || db.calls != 1 || db.query != "SELECT logistics.service_request_for_customer_key($1::uuid,$2::uuid)" || len(db.args) != 2 {
		t.Fatalf("lookup failed: status=%d calls=%d query=%q", w.Code, db.calls, db.query)
	}
	w = httptest.NewRecorder()
	a.GetCustomerServiceRequestByRequestId(w, requestBody(""), uuid.Nil, httpapi.GetCustomerServiceRequestByRequestIdParams{})
	if w.Code != 400 || db.calls != 1 {
		t.Fatal("nil key reached storage")
	}
	a = New(db, denied, authorized)
	w = httptest.NewRecorder()
	a.GetCustomerServiceRequestByRequestId(w, requestBody(""), requestID, httpapi.GetCustomerServiceRequestByRequestIdParams{})
	if w.Code != 403 || db.calls != 1 {
		t.Fatal("lookup must authenticate the customer before accessing storage")
	}
	db.result = nil
	a = New(db, authorized, denied)
	w = httptest.NewRecorder()
	a.GetCustomerServiceRequestByRequestId(w, requestBody(""), requestID, httpapi.GetCustomerServiceRequestByRequestIdParams{})
	if w.Code != 404 {
		t.Fatalf("unknown key: %d", w.Code)
	}
}
