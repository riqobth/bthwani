package services

import (
	"fmt"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
)

func executionTestReceipt(action, status string, revision, eventRevision int, completed bool) string {
	const start = "2026-12-24T10:00:00.123456Z"
	const finish = "2026-12-24T11:00:00.123456Z"
	completion, occurred := "null", start
	if completed {
		completion = `"` + finish + `"`
	}
	if action == "complete" {
		occurred = finish
	}
	return fmt.Sprintf(`{"request":{"id":7,"revision":%d,"status":%q,"acceptedQuoteRevision":3,
		"acceptedAt":"2026-12-24T09:00:00Z","quote":{"revision":3},
		"executionStartedAt":%q,"executionCompletedAt":%s},
		"event":{"action":%q,"revision":%d,"acceptedQuoteRevision":3,"occurredAt":%q}}`,
		revision, status, start, completion, action, eventRevision, occurred)
}

func TestOperatorServiceExecution(t *testing.T) {
	const command = `{"commandId":"12345678-1234-4234-8234-123456789abc","revision":4,"action":"start"}`
	db := &testDB{result: []byte(executionTestReceipt("start", "in_progress", 5, 5, false))}
	a := New(db, authorized, authorized)
	w := httptest.NewRecorder()
	a.RecordOperatorServiceExecution(w, requestBody(command), 7)
	if w.Code != 200 || db.calls != 1 || len(db.args) != 5 ||
		db.query != "SELECT logistics.record_service_execution($1::uuid,$2::bigint,$3::bigint,$4::uuid,$5::text)" ||
		db.args[1] != int64(7) || db.args[2] != int64(4) || db.args[4] != "start" {
		t.Fatalf("status=%d calls=%d query=%q args=%v", w.Code, db.calls, db.query, db.args)
	}
	if w.Header().Get("Cache-Control") != "no-store" {
		t.Fatal("execution response must not be cached")
	}
	for _, body := range []string{
		`{}`,
		strings.Replace(command, `"revision":4`, `"revision":0`, 1),
		strings.Replace(command, `"revision":4`, `"revision":4.0`, 1),
		strings.Replace(command, `"action":"start"`, `"action":"cancel"`, 1),
		strings.Replace(command, "12345678-1234-4234-8234-123456789abc", "00000000-0000-0000-0000-000000000000", 1),
		strings.Replace(command, `"action":"start"`, `"action":"start","action":"complete"`, 1),
		strings.Replace(command, `"action":"start"`, `"action":"start","personId":9`, 1),
	} {
		w = httptest.NewRecorder()
		a.RecordOperatorServiceExecution(w, requestBody(body), 7)
		if w.Code != 400 || db.calls != 1 {
			t.Fatalf("invalid command reached storage: status=%d calls=%d", w.Code, db.calls)
		}
	}
	w = httptest.NewRecorder()
	a.RecordOperatorServiceExecution(w, requestBody(command), 0)
	if w.Code != 400 || db.calls != 1 {
		t.Fatal("invalid request id reached storage")
	}
	w = httptest.NewRecorder()
	New(db, authorized, denied).RecordOperatorServiceExecution(w, requestBody(command), 7)
	if w.Code != 403 || db.calls != 1 {
		t.Fatal("authorization must precede storage")
	}
}

func TestExecutionReceiptAndErrors(t *testing.T) {
	for _, tc := range []struct {
		name, action, status string
		revision, event      int
		completed, valid     bool
	}{
		{"start", "start", "in_progress", 5, 5, false, true},
		{"start replay after completion", "start", "completed", 6, 5, true, true},
		{"complete", "complete", "completed", 6, 6, true, true},
		{"wrong status", "start", "accepted", 5, 5, false, false},
		{"future revision", "start", "completed", 7, 5, true, false},
		{"missing completion", "complete", "completed", 5, 5, false, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			raw := []byte(executionTestReceipt(tc.action, tc.status, tc.revision, tc.event, tc.completed))
			expected := int64(tc.event - 1)
			if validExecutionReceipt(raw, 7, expected, tc.action) != tc.valid {
				t.Fatal("unexpected receipt validation")
			}
			if validExecutionReceipt(raw, 8, expected, tc.action) {
				t.Fatal("receipt for a different request accepted")
			}
		})
	}
	const body = `{"commandId":"12345678-1234-4234-8234-123456789abc","revision":4,"action":"start"}`
	for _, tc := range []struct {
		code   string
		status int
	}{{"42501", 403}, {"22023", 400}, {"23505", 409}, {"40001", 409}, {"08006", 503}} {
		t.Run(tc.code, func(t *testing.T) {
			db := &testDB{err: &pgconn.PgError{Code: tc.code}}
			w := httptest.NewRecorder()
			New(db, authorized, authorized).RecordOperatorServiceExecution(w, requestBody(body), 7)
			if w.Code != tc.status {
				t.Fatalf("status=%d want=%d", w.Code, tc.status)
			}
		})
	}
	for _, tc := range []struct {
		raw    []byte
		status int
	}{{nil, 404}, {[]byte("null"), 404}, {[]byte(`{"request":{}}`), 503}, {[]byte("{"), 503}} {
		db := &testDB{result: tc.raw}
		w := httptest.NewRecorder()
		New(db, authorized, authorized).RecordOperatorServiceExecution(w, requestBody(body), 7)
		if w.Code != tc.status {
			t.Fatalf("raw=%q status=%d want=%d", tc.raw, w.Code, tc.status)
		}
	}
}
