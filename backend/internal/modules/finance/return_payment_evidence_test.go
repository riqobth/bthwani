package finance

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type evidenceQuery struct {
	financequeries.DBTX
	data  string
	err   error
	calls int
}

func (q *evidenceQuery) QueryRow(context.Context, string, ...any) pgx.Row {
	q.calls++
	return q
}

func (q *evidenceQuery) Scan(dst ...any) error {
	if q.err != nil {
		return q.err
	}
	*dst[0].(*[]byte) = []byte(q.data)
	return nil
}

func evidenceFinance(q *evidenceQuery) Finance {
	return Finance{
		queries: financequeries.New(q),
		requireOperator: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
			return uuid.MustParse("a1111111-1111-4111-8111-111111111111"), true
		},
	}
}

func TestReturnEvidenceRejectsAmbiguousCursorBeforeReading(t *testing.T) {
	q := &evidenceQuery{}
	api := evidenceFinance(q)
	for _, query := range []string{
		"?beforeOrder=2", "?beforeItem=2", "?beforeOrder=02&beforeItem=3",
		"?beforeOrder=2&beforeOrder=3&beforeItem=4", "?beforeOrder=0&beforeItem=1",
		"?includeAttestation=true&includeAttestation=false",
	} {
		w := httptest.NewRecorder()
		api.ListReturnPaymentEvidence(w, httptest.NewRequest(http.MethodGet, "/operator/returns/payment-evidence"+query, nil), httpapi.ListReturnPaymentEvidenceParams{})
		if w.Code != http.StatusBadRequest || q.calls != 0 {
			t.Fatalf("ambiguous cursor reached evidence read: %s (%d)", query, w.Code)
		}
	}
}

func TestReturnEvidenceListDoesNotExposeMalformedOrUnscopedRead(t *testing.T) {
	for _, tc := range []struct {
		name string
		data string
		err  error
		want int
	}{
		{"empty scoped queue", `{"items":[],"more":false}`, nil, 200},
		{"ambiguous database state", "400", nil, 400},
		{"revoked Operator", "403", nil, 403},
		{"unknown boundary", "404", nil, 404},
		{"unavailable database", "", errors.New("private database diagnostic"), 503},
		{"truncated page", `{"items":[],"more":true}`, nil, 503},
		{"missing rows", `{"private":"do not expose"}`, nil, 503},
		{"invalid payload", "]", nil, 503},
	} {
		t.Run(tc.name, func(t *testing.T) {
			q := &evidenceQuery{data: tc.data, err: tc.err}
			w := httptest.NewRecorder()
			evidenceFinance(q).ListReturnPaymentEvidence(w, httptest.NewRequest(http.MethodGet, "/operator/returns/payment-evidence?beforeOrder=2&beforeItem=3", nil), httpapi.ListReturnPaymentEvidenceParams{})
			if w.Code != tc.want || q.calls != 1 || strings.Contains(w.Body.String(), "private") {
				t.Fatalf("invalid scoped read result: %d (%d calls)", w.Code, q.calls)
			}
		})
	}
}

func TestEvidenceAttestationDoesNotAcceptWrongOrMissingReceipt(t *testing.T) {
	version := strings.Repeat("a", 64)
	for _, tc := range []struct {
		name, data string
		want       int
	}{
		{"version changed", "409", 409},
		{"invalid previously inspected line", "400", 400},
		{"scope withdrawn", "403", 403},
		{"line not visible", "404", 404},
		{"missing recorded time", `{"version":"` + version + `","state":"recorded","recordedAt":null}`, 503},
		{"mismatched version", `{"version":"` + strings.Repeat("b", 64) + `","state":"recorded","recordedAt":"2026-12-17T01:00:00Z"}`, 503},
		{"wrong receipt state", `{"version":"` + version + `","state":"pending","recordedAt":"2026-12-17T01:00:00Z"}`, 503},
		{"exact receipt", `{"version":"` + version + `","state":"recorded","recordedAt":"2026-12-17T01:00:00Z"}`, 200},
	} {
		t.Run(tc.name, func(t *testing.T) {
			q := &evidenceQuery{data: tc.data}
			w := httptest.NewRecorder()
			r := httptest.NewRequest(http.MethodPut, "/operator/returns/19/items/3/evidence-attestation", strings.NewReader(`{"version":"`+version+`"}`))
			r.Header.Set("Content-Type", "application/json")
			evidenceFinance(q).AttestReturnPaymentEvidence(w, r, 19, 3)
			if w.Code != tc.want || q.calls != 1 || (tc.want != 200 && strings.Contains(w.Body.String(), "recorded")) {
				t.Fatalf("invalid acknowledgement: %d (%d calls)", w.Code, q.calls)
			}
		})
	}
}
