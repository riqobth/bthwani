package support

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestSupportCasePageMatchesLatestMessage(t *testing.T) {
	const caseJSON = `{"id":9,"orderId":8,"latestMessageId":7,"state":"open","subject":"Title","createdAt":"2026-01-01T00:00:00Z"}`
	beforeLatest, afterLatest := int64(7), int64(8)
	for _, tc := range []struct {
		name   string
		items  string
		before *int64
		want   int
	}{
		{"first page", `[{"id":7,"role":"customer","body":"Text","createdAt":"2026-01-01T00:00:00Z"}]`, nil, 200},
		{"missing latest", `[]`, nil, 503},
		{"stale latest", `[{"id":6,"role":"customer","body":"Text","createdAt":"2026-01-01T00:00:00Z"}]`, nil, 503},
		{"newer than latest", `[{"id":8,"role":"customer","body":"Text","createdAt":"2026-01-01T00:00:00Z"}]`, nil, 503},
		{"cursor above latest", `[]`, &afterLatest, 503},
		{"cursor above latest with message", `[{"id":7,"role":"customer","body":"Text","createdAt":"2026-01-01T00:00:00Z"}]`, &afterLatest, 200},
		{"older page", `[{"id":6,"role":"operator","body":"Text","createdAt":"2026-01-01T00:00:00Z"}]`, &beforeLatest, 200},
		{"empty older page", `[]`, &beforeLatest, 200},
	} {
		t.Run(tc.name, func(t *testing.T) {
			s := Support{queries: queries.New(supportReadback{payload: `{"case":` + caseJSON + `,"items":` + tc.items + `,"more":false}`}), customer: supportSubject}
			for _, operator := range []bool{false, true} {
				s.operator = supportSubject
				w, r := httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, "/", nil)
				r.Header.Set("Authorization", "fixture")
				if operator {
					s.ReadOperatorSupportCase(w, r, 9, httpapi.ReadOperatorSupportCaseParams{Before: tc.before})
				} else {
					s.ReadCustomerSupportCase(w, r, 9, httpapi.ReadCustomerSupportCaseParams{Before: tc.before})
				}
				if w.Code != tc.want {
					t.Fatalf("operator %t: status %d, want %d; body %q", operator, w.Code, tc.want, w.Body.String())
				}
			}
		})
	}
}
