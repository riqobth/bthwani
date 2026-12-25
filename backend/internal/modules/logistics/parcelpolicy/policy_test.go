package parcelpolicy

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

type testDB struct {
	calls int
	query string
	args  []any
	row   testRow
}

type testRow struct {
	raw string
	err error
}

func (r testRow) Scan(dest ...any) error {
	if r.err != nil {
		return r.err
	}
	*dest[0].(*[]byte) = []byte(r.raw)
	return nil
}

func (db *testDB) QueryRow(_ context.Context, query string, args ...any) pgx.Row {
	db.calls++
	db.query = query
	db.args = args
	return db.row
}

func allow(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
	return uuid.MustParse("99513000-0000-4000-8000-000000000001"), true
}

func deny(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
	w.WriteHeader(http.StatusForbidden)
	return uuid.Nil, false
}

const validBody = `{"requestId":"99513000-0000-4000-8000-000000000002","expectedVersion":0,"allowedItemTypes":["documents"],"allowedSizeClasses":["small"],"maxWeightGrams":1000,"returnReasons":["recipient_refused"]}`

func request(body string) *http.Request {
	r := httptest.NewRequest(http.MethodPost, "/operator/logistics/parcel-policy", strings.NewReader(body))
	r.Header.Set("Content-Type", "application/json")
	return r
}

func TestPublishValidatesBeforeStorage(t *testing.T) {
	for _, body := range []string{
		`{}`,
		strings.Replace(validBody, `"expectedVersion":0`, `"expectedVersion":-1`, 1),
		strings.Replace(validBody, `"maxWeightGrams":1000`, `"maxWeightGrams":500001`, 1),
		strings.Replace(validBody, `["documents"]`, `[]`, 1),
		strings.Replace(validBody, `["small"]`, `["small","small"]`, 1),
		strings.Replace(validBody, `["recipient_refused"]`, `["unknown"]`, 1),
		strings.Replace(validBody, `"returnReasons":["recipient_refused"]`, `"returnReasons":null`, 1),
		strings.Replace(validBody, "99513000-0000-4000-8000-000000000002", "00000000-0000-0000-0000-000000000000", 1),
		strings.Replace(validBody, `"expectedVersion":0`, `"expectedVersion":0,"expectedVersion":1`, 1),
	} {
		db := &testDB{}
		p := New(db, allow, allow)
		w := httptest.NewRecorder()
		p.PublishOperatorParcelPolicy(w, request(body))
		if w.Code != http.StatusBadRequest || db.calls != 0 {
			t.Fatalf("invalid request reached storage: %s, status %d, calls %d", body, w.Code, db.calls)
		}
	}
}

func TestPublishUsesExplicitOperatorAndPolicy(t *testing.T) {
	db := &testDB{row: testRow{raw: `{"version":1,"allowedItemTypes":["documents"],"allowedSizeClasses":["small"],"maxWeightGrams":1000,"returnReasons":[],"publishedAt":"2026-12-24T00:00:00Z"}`}}
	p := New(db, allow, deny)
	w := httptest.NewRecorder()
	p.PublishOperatorParcelPolicy(w, request(validBody))
	if w.Code != http.StatusForbidden || db.calls != 0 {
		t.Fatal("unauthorized publication reached storage")
	}
	p = New(db, allow, allow)
	w = httptest.NewRecorder()
	p.PublishOperatorParcelPolicy(w, request(validBody))
	if w.Code != http.StatusOK || db.calls != 1 || !strings.Contains(db.query, "publish_parcel_policy") || len(db.args) != 7 || !json.Valid(w.Body.Bytes()) {
		t.Fatalf("publication status %d, calls %d, query %q", w.Code, db.calls, db.query)
	}
	if w.Header().Get("Cache-Control") != "no-store" {
		t.Fatal("policy response must not be cached")
	}
}

func TestPolicyReadAndErrors(t *testing.T) {
	db := &testDB{row: testRow{raw: "null"}}
	p := New(db, allow, deny)
	w := httptest.NewRecorder()
	p.GetCustomerParcelPolicy(w, request(""))
	if w.Code != http.StatusOK || strings.TrimSpace(w.Body.String()) != "null" {
		t.Fatalf("unconfigured policy: %d %s", w.Code, w.Body.String())
	}
	w = httptest.NewRecorder()
	p.GetOperatorParcelPolicy(w, request(""))
	if w.Code != http.StatusForbidden || db.calls != 1 {
		t.Fatal("operator read was not authorized")
	}
	p = New(db, allow, allow)
	for code, status := range map[string]int{"42501": 403, "22023": 400, "23505": 409, "40001": 409, "XX000": 503} {
		db.row = testRow{err: &pgconn.PgError{Code: code}}
		w = httptest.NewRecorder()
		p.GetOperatorParcelPolicy(w, request(""))
		if w.Code != status {
			t.Fatalf("SQLSTATE %s: got %d, want %d", code, w.Code, status)
		}
	}
}
