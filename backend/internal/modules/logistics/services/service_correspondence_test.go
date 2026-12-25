package services

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const correspondenceFixture = `{"id":12,"serviceRequestId":7,"role":"customer","body":"مرحبا","sentAt":"2026-12-24T10:00:00Z"}`
const correspondenceCommand = `{"requestId":"12345678-1234-4234-8234-123456789abc","body":"مرحبا"}`

func TestServiceCorrespondenceSend(t *testing.T) {
	for _, operator := range []bool{false, true} {
		t.Run(fmt.Sprint(operator), func(t *testing.T) {
			fixture := correspondenceFixture
			if operator {
				fixture = strings.Replace(fixture, `"customer"`, `"operator"`, 1)
			}
			db := &testDB{result: []byte(fixture)}
			a := New(db, authorized, authorized)
			w := httptest.NewRecorder()
			if operator {
				a.SendOperatorServiceCorrespondence(w, requestBody(correspondenceCommand), 7)
			} else {
				a.SendCustomerServiceCorrespondence(w, requestBody(correspondenceCommand), 7)
			}
			if w.Code != 200 || db.calls != 1 || len(db.args) != 5 ||
				db.query != "SELECT logistics.send_service_correspondence($1::uuid,$2::bigint,$3::boolean,$4::uuid,$5::text)" ||
				db.args[1] != int64(7) || db.args[2] != operator || db.args[4] != "مرحبا" ||
				w.Header().Get("Cache-Control") != "no-store" {
				t.Fatalf("status=%d calls=%d query=%q args=%v headers=%v", w.Code, db.calls, db.query, db.args, w.Header())
			}
			assertJSONEqual(t, w.Body.Bytes(), fixture)
		})
	}

	db := &testDB{result: []byte(correspondenceFixture)}
	a := New(db, authorized, denied)
	for _, body := range []string{
		`{}`,
		`{"requestId":"00000000-0000-0000-0000-000000000000","body":"مرحبا"}`,
		`{"requestId":"12345678-1234-4234-8234-123456789abc","body":""}`,
		`{"requestId":"12345678-1234-4234-8234-123456789abc","body":" مرحبا"}`,
		`{"requestId":"12345678-1234-4234-8234-123456789abc","body":"\ud800"}`,
		`{"requestId":"12345678-1234-4234-8234-123456789abc","body":"a","body":"b"}`,
		`{"requestId":"12345678-1234-4234-8234-123456789abc","body":"a","role":"operator"}`,
		strings.Replace(correspondenceCommand, "مرحبا", strings.Repeat("أ", 1001), 1),
	} {
		w := httptest.NewRecorder()
		a.SendCustomerServiceCorrespondence(w, requestBody(body), 7)
		if w.Code != 400 || db.calls != 0 {
			t.Fatalf("invalid input reached storage: status=%d calls=%d body=%s", w.Code, db.calls, body)
		}
	}
	w := httptest.NewRecorder()
	a.SendOperatorServiceCorrespondence(w, requestBody(correspondenceCommand), 7)
	if w.Code != 403 || db.calls != 0 {
		t.Fatal("unauthorized operator reached storage")
	}
	w = httptest.NewRecorder()
	a.SendCustomerServiceCorrespondence(w, requestBody(correspondenceCommand), 0)
	if w.Code != 400 || db.calls != 0 {
		t.Fatal("invalid request identifier reached storage")
	}
}

func TestServiceCorrespondenceReceiptBinding(t *testing.T) {
	for _, tc := range []struct {
		name, raw string
		status    int
	}{
		{"valid", correspondenceFixture, 200},
		{"wrong request", strings.Replace(correspondenceFixture, `"serviceRequestId":7`, `"serviceRequestId":8`, 1), 503},
		{"wrong role", strings.Replace(correspondenceFixture, `"customer"`, `"operator"`, 1), 503},
		{"wrong body", strings.Replace(correspondenceFixture, "مرحبا", "different", 1), 503},
		{"invalid role", strings.Replace(correspondenceFixture, `"customer"`, `"captain"`, 1), 503},
		{"invalid id", strings.Replace(correspondenceFixture, `"id":12`, `"id":0`, 1), 503},
		{"missing timestamp", strings.Replace(correspondenceFixture, `"sentAt":"2026-12-24T10:00:00Z"`, `"sentAt":null`, 1), 503},
		{"private field", strings.TrimSuffix(correspondenceFixture, "}") + `,"senderPersonId":9}`, 503},
		{"invalid JSON", `{`, 503},
		{"trailing JSON", correspondenceFixture + `{}`, 503},
		{"not found", "null", 404},
	} {
		t.Run(tc.name, func(t *testing.T) {
			db := &testDB{result: []byte(tc.raw)}
			w := httptest.NewRecorder()
			New(db, authorized, authorized).SendCustomerServiceCorrespondence(w, requestBody(correspondenceCommand), 7)
			if w.Code != tc.status {
				t.Fatalf("status=%d want=%d body=%s", w.Code, tc.status, w.Body.String())
			}
		})
	}
	for _, tc := range []struct {
		code   string
		status int
	}{{"22023", 400}, {"22P02", 400}, {"P0409", 409}, {"P0429", 429}, {"40001", 503}, {"23505", 503}, {"42501", 403}, {"08006", 503}} {
		t.Run(tc.code, func(t *testing.T) {
			db := &testDB{err: &pgconn.PgError{Code: tc.code}}
			w := httptest.NewRecorder()
			New(db, authorized, authorized).SendCustomerServiceCorrespondence(w, requestBody(correspondenceCommand), 7)
			if w.Code != tc.status {
				t.Fatalf("status=%d want=%d", w.Code, tc.status)
			}
		})
	}
}

func TestServiceCorrespondencePages(t *testing.T) {
	older := strings.Replace(correspondenceFixture, `"id":12`, `"id":11`, 1)
	older = strings.Replace(older, `"customer"`, `"operator"`, 1)
	for _, tc := range []struct {
		name, raw, query string
		operator         bool
		status, calls    int
	}{
		{"empty", `{"items":[],"more":false}`, "", false, 200, 1},
		{"customer page", `{"items":[` + correspondenceFixture + "," + older + `],"more":false}`, "before=13", false, 200, 1},
		{"operator page", `{"items":[` + correspondenceFixture + `],"more":false}`, "", true, 200, 1},
		{"invalid role", `{"items":[` + strings.Replace(correspondenceFixture, `"customer"`, `"captain"`, 1) + `],"more":false}`, "", false, 503, 1},
		{"cursor violated", `{"items":[` + correspondenceFixture + `],"more":false}`, "before=12", false, 503, 1},
		{"wrong request", `{"items":[` + strings.Replace(correspondenceFixture, `"serviceRequestId":7`, `"serviceRequestId":8`, 1) + `],"more":false}`, "", false, 503, 1},
		{"not descending", `{"items":[` + older + "," + correspondenceFixture + `],"more":false}`, "", false, 503, 1},
		{"duplicate", `{"items":[` + older + "," + older + `],"more":false}`, "", false, 503, 1},
		{"bad more", `{"items":[],"more":true}`, "", false, 503, 1},
		{"missing more", `{"items":[]}`, "", false, 503, 1},
		{"null items", `{"items":null,"more":false}`, "", false, 503, 1},
		{"extra field", `{"items":[],"more":false,"private":"x"}`, "", false, 503, 1},
		{"invalid cursor", `{}`, "before=0", false, 400, 0},
		{"duplicate cursor", `{}`, "before=1&before=2", false, 400, 0},
		{"unknown query", `{}`, "before=1&other=1", false, 400, 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			db := &testDB{result: []byte(tc.raw)}
			a := New(db, authorized, authorized)
			r := requestBody("")
			r.URL.RawQuery = tc.query
			w := httptest.NewRecorder()
			if tc.operator {
				a.ListOperatorServiceCorrespondence(w, r, 7, httpapi.ListOperatorServiceCorrespondenceParams{})
			} else {
				a.ListCustomerServiceCorrespondence(w, r, 7, httpapi.ListCustomerServiceCorrespondenceParams{})
			}
			if w.Code != tc.status || db.calls != tc.calls {
				t.Fatalf("status=%d calls=%d want=%d/%d", w.Code, db.calls, tc.status, tc.calls)
			}
			if tc.calls == 1 && (len(db.args) != 4 || db.args[1] != int64(7) || db.args[2] != tc.operator ||
				db.query != "SELECT logistics.service_correspondence($1::uuid,$2::bigint,$3::boolean,$4::bigint)") {
				t.Fatalf("unexpected query=%q args=%v", db.query, db.args)
			}
			if tc.query == "before=13" && db.args[3] != int64(13) {
				t.Fatalf("cursor missing from query args %v", db.args)
			}
		})
	}
	// Current authorization is checked before even a valid cursor reaches SQL.
	db := &testDB{result: []byte(`{"items":[],"more":false}`)}
	w := httptest.NewRecorder()
	New(db, denied, authorized).ListCustomerServiceCorrespondence(w, requestBody(""), 7, httpapi.ListCustomerServiceCorrespondenceParams{})
	if w.Code != http.StatusForbidden || db.calls != 0 {
		t.Fatal("unauthorized customer reached storage")
	}
}

func TestServiceCorrespondenceUUIDAndTextBounds(t *testing.T) {
	// A JSON-escaped supplementary character occupies 12 bytes per rune.
	body := strings.Repeat("😀", 1000)
	escaped := strings.Repeat(`\ud83d\ude00`, 1000)
	command := strings.Replace(correspondenceCommand, "مرحبا", escaped, 1)
	command = strings.Replace(command, "123456789abc", "123456789ABC", 1)
	db := &testDB{result: []byte(strings.Replace(correspondenceFixture, "مرحبا", body, 1))}
	w := httptest.NewRecorder()
	New(db, authorized, authorized).SendCustomerServiceCorrespondence(w, requestBody(command), 7)
	if w.Code != 200 || db.calls != 1 || db.args[4] != body {
		t.Fatalf("valid escaped text or uppercase UUID rejected: status=%d calls=%d", w.Code, db.calls)
	}
	for _, bad := range []string{
		strings.Replace(command, escaped, escaped+`\ud83d\ude00`, 1),
		strings.Replace(correspondenceCommand, "12345678-1234-4234-8234-123456789abc", "12345678123442348234123456789abc", 1),
		strings.Replace(correspondenceCommand, "12345678-1234-4234-8234-123456789abc", "urn:uuid:12345678-1234-4234-8234-123456789abc", 1),
	} {
		w = httptest.NewRecorder()
		New(db, authorized, authorized).SendCustomerServiceCorrespondence(w, requestBody(bad), 7)
		if w.Code != 400 || db.calls != 1 {
			t.Fatalf("invalid text or UUID reached storage: status=%d calls=%d", w.Code, db.calls)
		}
	}
}
