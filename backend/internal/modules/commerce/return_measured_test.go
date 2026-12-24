package commerce

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
)

type measuredReturnQuery struct {
	commercequeries.DBTX
	query string
	args  []any
	calls int
	data  string
}

func (q *measuredReturnQuery) QueryRow(_ context.Context, query string, args ...any) pgx.Row {
	q.query, q.args, q.calls = query, args, q.calls+1
	return q
}
func (q *measuredReturnQuery) Scan(dest ...any) error {
	*dest[0].(*[]byte) = []byte(q.data)
	return nil
}

func TestMeasuredReturnInspectionRequiresExactPhysicalInput(t *testing.T) {
	q := &measuredReturnQuery{data: "409"}
	api := Commerce{queries: commercequeries.New(q), requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("a1111111-1111-4111-8111-111111111111"), true
	}}
	for _, body := range []string{
		`{"action":"receive","measurement":{"kind":"mass","receivedBase":0}}`,
		`{"action":"receive","measurement":{"kind":"mass","receivedBase":1.5}}`,
		`{"action":"receive","measurement":{"kind":"mass","receivedBase":2147483648}}`,
		`{"action":"receive","measurement":{"kind":"mass","receivedBase":10,"receivedBase":20}}`,
		`{"action":"receive","measurement":{"kind":"mass","receivedBase":10,"extra":1}}`,
		`{"action":"receive","measurement":{"kind":"mass","receivedBase":10},"quantity":1}`,
		`{"action":"inspect","measurement":{"kind":"mass","receivedBase":10}}`,
		`{"action":"inspect","condition":"damaged","measurement":null}`,
	} {
		w := httptest.NewRecorder()
		r := httptest.NewRequest(http.MethodPut, "/stores/7/orders/19/returns/3", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		api.RecordReturnInspection(w, r, 7, 19, 3)
		if w.Code != 400 || q.calls != 0 {
			t.Fatalf("accepted malformed proof %s: %d", body, w.Code)
		}
	}
	for _, body := range []string{
		`{"action":"receive","measurement":{"kind":"mass","receivedBase":400}}`,
		`{"action":"inspect","condition":"damaged","measurement":{"kind":"mass","receivedBase":400}}`,
	} {
		w := httptest.NewRecorder()
		r := httptest.NewRequest(http.MethodPut, "/stores/7/orders/19/returns/3", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		api.RecordReturnInspection(w, r, 7, 19, 3)
		if w.Code != 409 || !strings.Contains(q.query, "record_measured_return_inspection") ||
			q.args[4] != "mass" || q.args[5] != int32(400) {
			t.Fatalf("physical proof did not reach owner: %d %s", w.Code, q.query)
		}
	}
}
