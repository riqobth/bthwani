package support

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const reviewVersion = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const reviewEvidence = `{"commerce":{"order":{"id":7,"storeId":8,"status":"completed","method":null,"source":null,"revision":1},"report":null,"returns":[],"returnsTruncated":false},"fulfillment":{"stage":null,"captainId":null,"events":[],"eventsTruncated":false},"commission":{"source":"missing","agreementId":null}}`

func TestResponsibilityHandlers(t *testing.T) {
	op := uuid.MustParse("11111111-1111-4111-8111-111111111111")
	key := "22222222-2222-4222-8222-222222222222"
	page := `{"caseId":1,"orderId":7,"itemId":null,"evidenceVersion":"` + reviewVersion +
		`","evidence":` + reviewEvidence + `,"currentRevision":0,"items":[],"more":false}`
	saved := `{"id":3,"caseId":1,"revision":1,"actorId":9,"proposal":"unresolved","reason":"Review","referred":true,"evidenceVersion":"` +
		reviewVersion + `","evidence":` + reviewEvidence + `,"createdAt":"2026-01-01T00:00:00Z"}`
	body := `{"requestId":"` + key + `","expectedRevision":0,"evidenceVersion":"` + reviewVersion + `","proposal":"unresolved","reason":"Review","referred":true}`
	guard := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return op, true }
	spy := &supportQuerySpy{value: page}
	s := Support{queries: queries.New(spy), customer: guard, operator: guard}
	request := func(method, data string) *http.Request {
		r := httptest.NewRequest(method, "/", strings.NewReader(data))
		r.Header.Set("Content-Type", "application/json")
		return r
	}
	w := httptest.NewRecorder()
	s.ReadOperatorSupportResponsibility(w, request("GET", ""), 1, httpapi.ReadOperatorSupportResponsibilityParams{})
	if w.Code != 200 || spy.calls != 1 || !strings.Contains(spy.query, "support.read_responsibility") {
		t.Fatalf("read: %d %s", w.Code, w.Body.String())
	}
	spy.value = saved
	w = httptest.NewRecorder()
	s.RecordOperatorSupportResponsibility(w, request("POST", body), 1)
	if w.Code != 200 || spy.calls != 2 || !strings.Contains(spy.query, "support.write_responsibility") {
		t.Fatalf("write: %d %s", w.Code, w.Body.String())
	}
	for _, bad := range []string{
		strings.Replace(body, `"referred":true`, `"referred":true,"Referred":false`, 1),
		strings.Replace(body, `"expectedRevision":0`, `"expectedRevision":0.0`, 1),
		strings.Replace(body, `"unresolved"`, `"confirmed"`, 1),
		strings.Replace(body, `"Review"`, `" Review"`, 1),
		strings.Replace(body, `"referred":true`, `"referred":null`, 1),
	} {
		w = httptest.NewRecorder()
		s.RecordOperatorSupportResponsibility(w, request("POST", bad), 1)
		if w.Code != 400 || spy.calls != 2 {
			t.Fatalf("invalid request reached storage: %d %s", w.Code, bad)
		}
	}
	spy.value = strings.Replace(page, `"id":7`, `"id":99`, 1)
	w = httptest.NewRecorder()
	s.ReadOperatorSupportResponsibility(w, request("GET", ""), 1, httpapi.ReadOperatorSupportResponsibilityParams{})
	if w.Code != 503 {
		t.Fatalf("cross-order evidence: %d", w.Code)
	}
	spy.value = `{"items":[],"more":false}`
	w = httptest.NewRecorder()
	s.ListOperatorSupportResponsibilityQueue(w, request("GET", ""), httpapi.ListOperatorSupportResponsibilityQueueParams{})
	if w.Code != 200 {
		t.Fatalf("queue: %d %s", w.Code, w.Body.String())
	}
	spy.value = "403"
	w = httptest.NewRecorder()
	s.ListOperatorSupportResponsibilityQueue(w, request("GET", ""), httpapi.ListOperatorSupportResponsibilityQueueParams{})
	if w.Code != 403 {
		t.Fatalf("queue denial: %d", w.Code)
	}
}
