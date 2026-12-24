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
	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type supportReadback struct {
	queries.DBTX
	payload string
	status  int32
	err     error
}

func (s supportReadback) QueryRow(context.Context, string, ...any) pgx.Row { return s }
func (s supportReadback) Scan(dest ...any) error {
	if s.err != nil {
		return s.err
	}
	switch v := dest[0].(type) {
	case *[]byte:
		*v = []byte(s.payload)
	case *int32:
		*v = s.status
	default:
		return errors.New("unexpected support readback type")
	}
	return nil
}

func supportSubject(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	if r.Header.Get("Authorization") == "" {
		httpapi.WriteError(w, http.StatusUnauthorized)
		return uuid.Nil, false
	}
	return uuid.MustParse("10000000-0000-4000-8000-000000000001"), true
}

func TestSupportReadbackRejectsInvalidPages(t *testing.T) {
	const created = "2026-01-01T00:00:00Z"
	const validCase = `{"id":9,"orderId":8,"latestMessageId":7,"state":"open","subject":"Missing item","createdAt":"` + created + `"}`
	const validItem = `{"id":7,"caseId":9,"kind":"reply","createdAt":"` + created + `","read":false}`
	before := int64(7)
	for _, tc := range []struct {
		name, body string
		call       func(Support, *httptest.ResponseRecorder, *http.Request)
	}{
		{"case claims another case identity", `{"case":` + validCase + `,"items":[],"more":false}`, func(s Support, w *httptest.ResponseRecorder, r *http.Request) {
			s.ReadCustomerSupportCase(w, r, 10, httpapi.ReadCustomerSupportCaseParams{})
		}},
		{"nested private note", `{"case":` + strings.Replace(validCase, `{`, `{"internalNote":"secret",`, 1) + `,"items":[],"more":false}`, func(s Support, w *httptest.ResponseRecorder, r *http.Request) {
			s.ReadCustomerSupportCase(w, r, 9, httpapi.ReadCustomerSupportCaseParams{})
		}},
		{"open case exposes a resolution", `{"items":[` + strings.Replace(validCase, `"state":"open"`, `"state":"open","resolution":"Private draft"`, 1) + `],"more":false}`, func(s Support, w *httptest.ResponseRecorder, r *http.Request) {
			s.ListCustomerSupportCases(w, r, httpapi.ListCustomerSupportCasesParams{})
		}},
		{"private note page signals another page without a full current page", `{"items":[],"more":true}`, func(s Support, w *httptest.ResponseRecorder, r *http.Request) {
			s.ListOperatorSupportNotes(w, r, 9, httpapi.ListOperatorSupportNotesParams{})
		}},
		{"unread results include the exclusive cursor", `{"items":[` + validItem + `],"more":false}`, func(s Support, w *httptest.ResponseRecorder, r *http.Request) {
			s.ListCustomerSupportNotifications(w, r, httpapi.ListCustomerSupportNotificationsParams{Before: &before})
		}},
		{"history repeats a notification", `{"items":[` + validItem + "," + validItem + `],"more":false}`, func(s Support, w *httptest.ResponseRecorder, r *http.Request) {
			s.ListCustomerSupportNotificationHistory(w, r, httpapi.ListCustomerSupportNotificationHistoryParams{})
		}},
		{"escalation belongs to a different case", `{"caseId":10,"actorId":1,"reason":"Review","createdAt":"` + created + `"}`, func(s Support, w *httptest.ResponseRecorder, r *http.Request) {
			s.ReadOperatorSupportEscalation(w, r, 9)
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			s := Support{queries: queries.New(supportReadback{payload: tc.body}), customer: supportSubject, operator: supportSubject}
			w, r := httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, "/", nil)
			r.Header.Set("Authorization", "fixture")
			tc.call(s, w, r)
			if w.Code != http.StatusServiceUnavailable || strings.Contains(w.Body.String(), tc.body) {
				t.Fatalf("malformed readback: status %d, body %q", w.Code, w.Body.String())
			}
		})
	}
}

func TestSupportNotificationWriteStatus(t *testing.T) {
	for _, tc := range []struct {
		name string
		row  supportReadback
		id   int64
		auth bool
		want int
	}{
		{"signed out", supportReadback{}, 9, false, 401},
		{"invalid ID", supportReadback{}, 0, true, 400},
		{"storage outage", supportReadback{err: errors.New("fixture outage")}, 9, true, 503},
		{"unrecognized status", supportReadback{status: 409}, 9, true, 503},
		{"not owned", supportReadback{status: 404}, 9, true, 404},
		{"acknowledged", supportReadback{status: 200}, 9, true, 200},
	} {
		t.Run(tc.name, func(t *testing.T) {
			s := Support{queries: queries.New(tc.row), customer: supportSubject}
			w, r := httptest.NewRecorder(), httptest.NewRequest(http.MethodPost, "/", nil)
			if tc.auth {
				r.Header.Set("Authorization", "fixture")
			}
			s.ReadCustomerSupportNotification(w, r, tc.id)
			if w.Code != tc.want || strings.Contains(w.Body.String(), "fixture outage") {
				t.Fatalf("status %d, want %d; body %q", w.Code, tc.want, w.Body.String())
			}
		})
	}
}

func TestSupportRejectsInvalidCommandsBeforeStorage(t *testing.T) {
	s := Support{customer: supportSubject, operator: supportSubject}
	for _, tc := range []struct {
		name, body, contentType string
		call                    func(http.ResponseWriter, *http.Request)
	}{
		{"non-JSON case", `{}`, "text/plain", s.CreateCustomerSupportCase},
		{"fractional order identity", `{"orderId":1.1,"requestId":"10000000-0000-4000-8000-000000000001","subject":"Title","body":"Text"}`, "application/json", s.CreateCustomerSupportCase},
		{"reply without a canonical request ID", `{"requestId":"10000000000040008000000000000001","body":"Text"}`, "application/json", func(w http.ResponseWriter, r *http.Request) { s.ReplyCustomerSupportCase(w, r, 9) }},
		{"operator reply with invalid case identity", `{}`, "application/json", func(w http.ResponseWriter, r *http.Request) { s.ReplyOperatorSupportCase(w, r, 0) }},
		{"resolution with invalid case identity", `{"explanation":"Complete"}`, "application/json", func(w http.ResponseWriter, r *http.Request) { s.ResolveOperatorSupportCase(w, r, -1) }},
		{"private note with invalid control characters", `{"requestId":"10000000-0000-4000-8000-000000000001","body":"text\u0000"}`, "application/json", func(w http.ResponseWriter, r *http.Request) { s.AddOperatorSupportNote(w, r, 9) }},
		{"escalation with null reason", `{"requestId":"10000000-0000-4000-8000-000000000001","reason":null}`, "application/json", func(w http.ResponseWriter, r *http.Request) { s.EscalateOperatorSupportCase(w, r, 9) }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			w := httptest.NewRecorder()
			r := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tc.body))
			r.Header.Set("Content-Type", tc.contentType)
			r.Header.Set("Authorization", "fixture")
			tc.call(w, r)
			if w.Code != http.StatusBadRequest {
				t.Fatalf("invalid input reached past validation: status %d", w.Code)
			}
		})
	}
}

func TestOperatorOrderQueueValidation(t *testing.T) {
	order := int64(8)
	invalid := int64(0)
	const otherOrder = `{"items":[{"id":9,"orderId":12,"latestMessageId":7,"state":"open","subject":"Missing item","createdAt":"2026-01-01T00:00:00Z","resolution":null}],"more":false}`
	for _, tc := range []struct {
		name, query, auth string
		id                *int64
		want              int
	}{
		{"signed out", "?orderId=8", "", &order, 401},
		{"invalid", "?orderId=0", "fixture", &invalid, 400},
		{"duplicate", "?orderId=8&orderId=9", "fixture", &order, 400},
		{"wrong order returned", "?orderId=8", "fixture", &order, 503},
	} {
		t.Run(tc.name, func(t *testing.T) {
			s := Support{queries: queries.New(supportReadback{payload: otherOrder}), operator: supportSubject}
			w, r := httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, "/operator/support/cases"+tc.query, nil)
			if tc.auth != "" {
				r.Header.Set("Authorization", tc.auth)
			}
			s.ListOperatorSupportCases(w, r, httpapi.ListOperatorSupportCasesParams{OrderId: tc.id})
			if w.Code != tc.want {
				t.Fatalf("status %d, want %d", w.Code, tc.want)
			}
		})
	}
}

func TestSupportWriteReceiptsMatchIntentAndExcludePrivateFields(t *testing.T) {
	const key = "10000000-0000-4000-8000-000000000001"
	const caseJSON = `{"id":9,"orderId":8,"latestMessageId":7,"state":"open","subject":"Title","resolution":null,"createdAt":"2026-01-01T00:00:00Z"}`
	const resolvedJSON = `{"id":9,"orderId":8,"latestMessageId":7,"state":"resolved","subject":"Title","resolution":"Done","createdAt":"2026-01-01T00:00:00Z"}`
	const replyJSON = `{"id":7,"role":"customer","body":"Text","createdAt":"2026-01-01T00:00:00Z"}`
	const noteJSON = `{"id":6,"body":"Text","createdAt":"2026-01-01T00:00:00Z"}`
	create := `{"orderId":8,"requestId":"` + key + `","subject":"Title","body":"Text"}`
	reply := `{"requestId":"` + key + `","body":"Text"}`
	resolve := `{"explanation":"Done"}`
	for _, tc := range []struct {
		name, input, result string
		call                func(Support, http.ResponseWriter, *http.Request)
		want                int
	}{
		{"create", create, caseJSON, func(s Support, w http.ResponseWriter, r *http.Request) { s.CreateCustomerSupportCase(w, r) }, 200},
		{"wrong order", create, strings.Replace(caseJSON, `"orderId":8`, `"orderId":10`, 1), func(s Support, w http.ResponseWriter, r *http.Request) { s.CreateCustomerSupportCase(w, r) }, 503},
		{"wrong title", create, strings.Replace(caseJSON, `"Title"`, `"Other"`, 1), func(s Support, w http.ResponseWriter, r *http.Request) { s.CreateCustomerSupportCase(w, r) }, 503},
		{"private field", create, strings.Replace(caseJSON, `{`, `{"privateNote":"secret",`, 1), func(s Support, w http.ResponseWriter, r *http.Request) { s.CreateCustomerSupportCase(w, r) }, 503},
		{"reply", reply, replyJSON, func(s Support, w http.ResponseWriter, r *http.Request) { s.ReplyCustomerSupportCase(w, r, 9) }, 200},
		{"wrong reply role", reply, strings.Replace(replyJSON, `"customer"`, `"operator"`, 1), func(s Support, w http.ResponseWriter, r *http.Request) { s.ReplyCustomerSupportCase(w, r, 9) }, 503},
		{"operator reply", reply, strings.Replace(replyJSON, `"customer"`, `"operator"`, 1), func(s Support, w http.ResponseWriter, r *http.Request) { s.ReplyOperatorSupportCase(w, r, 9) }, 200},
		{"wrong reply body", reply, strings.Replace(replyJSON, `"Text"`, `"Other"`, 1), func(s Support, w http.ResponseWriter, r *http.Request) { s.ReplyCustomerSupportCase(w, r, 9) }, 503},
		{"resolve", resolve, resolvedJSON, func(s Support, w http.ResponseWriter, r *http.Request) { s.ResolveOperatorSupportCase(w, r, 9) }, 200},
		{"wrong resolved case", resolve, strings.Replace(resolvedJSON, `"id":9`, `"id":10`, 1), func(s Support, w http.ResponseWriter, r *http.Request) { s.ResolveOperatorSupportCase(w, r, 9) }, 503},
		{"wrong resolution", resolve, strings.Replace(resolvedJSON, `"Done"`, `"Other"`, 1), func(s Support, w http.ResponseWriter, r *http.Request) { s.ResolveOperatorSupportCase(w, r, 9) }, 503},
		{"note", reply, noteJSON, func(s Support, w http.ResponseWriter, r *http.Request) { s.AddOperatorSupportNote(w, r, 9) }, 200},
		{"wrong note body", reply, strings.Replace(noteJSON, `"Text"`, `"Other"`, 1), func(s Support, w http.ResponseWriter, r *http.Request) { s.AddOperatorSupportNote(w, r, 9) }, 503},
	} {
		t.Run(tc.name, func(t *testing.T) {
			s := Support{queries: queries.New(supportReadback{payload: tc.result}), customer: supportSubject, operator: supportSubject}
			w, r := httptest.NewRecorder(), httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tc.input))
			r.Header.Set("Authorization", "fixture")
			r.Header.Set("Content-Type", "application/json")
			tc.call(s, w, r)
			if w.Code != tc.want || strings.Contains(w.Body.String(), "secret") {
				t.Fatalf("status %d, want %d; body %q", w.Code, tc.want, w.Body.String())
			}
		})
	}
}
