package support

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type supportQuerySpy struct {
	calls int
	query string
	args  []any
	value any
	err   error
}

func (s *supportQuerySpy) Exec(context.Context, string, ...any) (pgconn.CommandTag, error) {
	return pgconn.CommandTag{}, errors.New("unexpected execution")
}

func (s *supportQuerySpy) Query(context.Context, string, ...any) (pgx.Rows, error) {
	return nil, errors.New("unexpected query")
}

func (s *supportQuerySpy) QueryRow(_ context.Context, query string, args ...any) pgx.Row {
	s.calls++
	s.query, s.args = query, args
	return supportQueryRow{value: s.value, err: s.err}
}

type supportQueryRow struct {
	value any
	err   error
}

func (r supportQueryRow) Scan(dest ...any) error {
	if r.err != nil {
		return r.err
	}
	switch target := dest[0].(type) {
	case *[]byte:
		*target = []byte(r.value.(string))
	case *int32:
		*target = r.value.(int32)
	default:
		return errors.New("unexpected scan destination")
	}
	return nil
}

func TestSupportHandlersRespectRoleAndValidateBeforeQuery(t *testing.T) {
	customer := uuid.MustParse("11111111-1111-4111-8111-111111111111")
	operator := uuid.MustParse("22222222-2222-4222-8222-222222222222")
	request := "33333333-3333-4333-8333-333333333333"
	tests := []struct {
		name, body, query string
		operator          bool
		value             any
		handle            func(Support, http.ResponseWriter, *http.Request, bool)
	}{
		{
			name: "create case", body: `{"orderId":7,"requestId":"` + request + `","subject":"Help","body":"Details"}`,
			query: "support.create_case", value: `{"id":1,"orderId":7,"latestMessageId":2,"subject":"Help","state":"open","resolution":null,"createdAt":"2026-01-01T00:00:00Z"}`,
			handle: func(s Support, w http.ResponseWriter, r *http.Request, valid bool) { s.CreateCustomerSupportCase(w, r) },
		},
		{
			name: "add note", body: `{"requestId":"` + request + `","body":"Internal note"}`,
			query: "support.add_note", operator: true, value: `{"id":3,"body":"Internal note","createdAt":"2026-01-01T00:00:00Z"}`,
			handle: func(s Support, w http.ResponseWriter, r *http.Request, valid bool) {
				id := int64(1)
				if !valid {
					id = 0
				}
				s.AddOperatorSupportNote(w, r, id)
			},
		},
		{
			name: "escalate case", body: `{"requestId":"` + request + `","reason":"Review"}`,
			query: "support.escalate", operator: true, value: `{"caseId":1,"actorId":4,"reason":"Review","createdAt":"2026-01-01T00:00:00Z"}`,
			handle: func(s Support, w http.ResponseWriter, r *http.Request, valid bool) {
				id := int64(1)
				if !valid {
					id = 0
				}
				s.EscalateOperatorSupportCase(w, r, id)
			},
		},
		{
			name: "read notification", query: "support.read_notification", value: int32(200),
			handle: func(s Support, w http.ResponseWriter, r *http.Request, valid bool) {
				id := int64(1)
				if !valid {
					id = 0
				}
				s.ReadCustomerSupportNotification(w, r, id)
			},
		},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			db := &supportQuerySpy{value: tc.value}
			allowed, customerCalls, operatorCalls := false, 0, 0
			guard := func(id uuid.UUID, calls *int) guard {
				return func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
					(*calls)++
					if !allowed {
						w.WriteHeader(http.StatusForbidden)
					}
					return id, allowed
				}
			}
			app := Support{queries: queries.New(db), customer: guard(customer, &customerCalls), operator: guard(operator, &operatorCalls)}
			call := func(valid bool) int {
				body := tc.body
				if !valid && tc.name == "create case" {
					body = `{"orderId":0}`
				}
				r := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(body))
				r.Header.Set("Content-Type", "application/json")
				w := httptest.NewRecorder()
				tc.handle(app, w, r, valid)
				return w.Code
			}
			if status := call(true); status != http.StatusForbidden || db.calls != 0 {
				t.Fatalf("denied request returned %d with %d queries", status, db.calls)
			}
			allowed = true
			if status := call(false); status != http.StatusBadRequest || db.calls != 0 {
				t.Fatalf("invalid request returned %d with %d queries", status, db.calls)
			}
			if status := call(true); status != http.StatusOK || db.calls != 1 || !strings.Contains(db.query, tc.query) {
				t.Fatalf("valid request returned %d with %d queries: %s", status, db.calls, db.query)
			}
			expected := customer
			if tc.operator {
				expected = operator
			}
			if subject, ok := db.args[0].(pgtype.UUID); !ok || !subject.Valid || subject.Bytes != expected {
				t.Fatalf("query received wrong subject: %v", db.args[0])
			}
			if (tc.operator && (operatorCalls != 3 || customerCalls != 0)) ||
				(!tc.operator && (customerCalls != 3 || operatorCalls != 0)) {
				t.Fatalf("wrong guards called: customer %d, operator %d", customerCalls, operatorCalls)
			}
			if tc.name == "read notification" {
				db.value = int32(500)
			} else {
				db.value = `{"unexpected":"database projection"}`
			}
			if status := call(true); status != http.StatusServiceUnavailable {
				t.Fatalf("invalid database result returned %d", status)
			}
			db.err = errors.New("database unavailable")
			if status := call(true); status != http.StatusServiceUnavailable {
				t.Fatalf("database failure returned %d", status)
			}
		})
	}
}

func TestCustomerSupportListRejectsRepeatedOrderFilter(t *testing.T) {
	db := &supportQuerySpy{value: `{"items":[],"more":false}`}
	guard := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("11111111-1111-4111-8111-111111111111"), true
	}
	app := Support{queries: queries.New(db), customer: guard}
	r := httptest.NewRequest(http.MethodGet, "/me/support/cases?orderId=7&orderId=8", nil)
	w := httptest.NewRecorder()
	app.ListCustomerSupportCases(w, r, httpapi.ListCustomerSupportCasesParams{})
	if w.Code != http.StatusBadRequest || db.calls != 0 {
		t.Fatalf("repeated order filter returned %d with %d queries", w.Code, db.calls)
	}
}

func TestCustomerSupportListBindsAndChecksOrder(t *testing.T) {
	order := int64(7)
	db := &supportQuerySpy{value: `{"items":[{"id":1,"orderId":7,"latestMessageId":2,"subject":"Help","state":"open","resolution":null,"createdAt":"2026-01-01T00:00:00Z"}],"more":false}`}
	guard := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("11111111-1111-4111-8111-111111111111"), true
	}
	app := Support{queries: queries.New(db), customer: guard}
	call := func(id int64) int {
		r := httptest.NewRequest(http.MethodGet, "/me/support/cases?orderId=7", nil)
		w := httptest.NewRecorder()
		app.ListCustomerSupportCases(w, r, httpapi.ListCustomerSupportCasesParams{OrderId: &id})
		return w.Code
	}
	if status := call(order); status != 200 || db.calls != 1 {
		t.Fatalf("valid scoped list returned %d with %d queries", status, db.calls)
	}
	if target, ok := db.args[2].(pgtype.Int8); !ok || !target.Valid || target.Int64 != order {
		t.Fatalf("order was not bound: %v", db.args)
	}
	if status := call(8); status != 503 {
		t.Fatalf("cross-order projection returned %d", status)
	}
	if status := call(0); status != 400 || db.calls != 2 {
		t.Fatalf("invalid order returned %d with %d queries", status, db.calls)
	}
	db.value = "404"
	if status := call(7); status != 404 {
		t.Fatalf("unavailable order returned %d", status)
	}
}
