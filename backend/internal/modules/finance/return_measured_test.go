package finance

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const measuredProof = `{"kind":"mass","baseUnit":"غ","requestedBase":400,"basisBase":1000,"rateMinor":1250,"currency":"YER","offerRevision":"9","amountMinor":500}`

func TestMeasuredAttestationRequiresCompleteExactProof(t *testing.T) {
	version := strings.Repeat("a", 64)
	receipt := `{"version":"` + version + `","state":"recorded","recordedAt":"2026-12-17T01:00:00Z"}`
	for _, tc := range []struct {
		proof string
		extra string
		want  int
	}{
		{measuredProof, "", 200},
		{strings.Replace(measuredProof, `"amountMinor":500`, `"amountMinor":501`, 1), "", 400},
		{strings.Replace(measuredProof, `"kind":"mass"`, `"kind":"mass","kind":"mass"`, 1), "", 400},
		{strings.Replace(measuredProof, `"offerRevision":"9"`, `"offerRevision":"09"`, 1), "", 400},
		{strings.Replace(measuredProof, `"baseUnit":"غ",`, "", 1), "", 400},
		{measuredProof, `,"couponReviewed":true`, 400},
		{"null", "", 400},
	} {
		q := &evidenceQuery{data: receipt}
		w := httptest.NewRecorder()
		body := `{"version":"` + version + `","measuredQuantity":` + tc.proof + tc.extra + `}`
		r := httptest.NewRequest(http.MethodPut, "/operator/returns/19/items/3/evidence-attestation", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		evidenceFinance(q).AttestReturnPaymentEvidence(w, r, 19, 3)
		if w.Code != tc.want || (tc.want == 400 && q.calls != 0) ||
			(tc.want == 200 && !strings.Contains(q.query, "attest_return_measured_evidence")) {
			t.Fatalf("unexpected measured attestation: %d %s", w.Code, body)
		}
	}
}

type evidencePages struct {
	financequeries.DBTX
	pages []string
	args  [][]any
}
type evidencePageRow string

func (r evidencePageRow) Scan(dest ...any) error { *dest[0].(*[]byte) = []byte(r); return nil }
func (q *evidencePages) QueryRow(_ context.Context, _ string, args ...any) pgx.Row {
	q.args = append(q.args, args)
	return evidencePageRow(q.pages[len(q.args)-1])
}

func measuredEvidenceRow(order int) map[string]any {
	var proof any
	_ = json.Unmarshal([]byte(measuredProof), &proof)
	return map[string]any{"orderId": order, "itemId": 3, "storeId": 7, "soldQuantity": 1, "returnedQuantity": 1,
		"currency": "YER", "lineTotalMinor": 500, "orderTotalMinor": 500, "measuredQuantity": proof}
}

func TestMeasuredEvidenceOptInAndLegacyPagination(t *testing.T) {
	encode := func(items []map[string]any, more bool) string {
		raw, err := json.Marshal(map[string]any{"items": items, "more": more})
		if err != nil {
			t.Fatal(err)
		}
		return string(raw)
	}
	items := make([]map[string]any, 20)
	for i := range items {
		items[i] = measuredEvidenceRow(100 - i)
	}
	legacy := map[string]any{"orderId": 10, "itemId": 4, "storeId": 7}
	for _, opt := range []bool{false, true} {
		q := &evidencePages{pages: []string{encode(items, true), encode([]map[string]any{legacy}, false)}}
		api := evidenceFinance(&evidenceQuery{})
		api.queries = financequeries.New(q)
		params := httpapi.ListReturnPaymentEvidenceParams{IncludeMeasured: &opt}
		w := httptest.NewRecorder()
		api.ListReturnPaymentEvidence(w, httptest.NewRequest(http.MethodGet, "/operator/returns/payment-evidence", nil), params)
		var page httpapi.ReturnPaymentEvidencePage
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &page) != nil {
			t.Fatalf("list failed: %d %s", w.Code, w.Body.String())
		}
		if opt {
			if len(q.args) != 1 || len(page.Items) != 20 || !page.More || page.Items[0].MeasuredQuantity == nil {
				t.Fatal("measured opt-in lost")
			}
		} else {
			if len(q.args) != 2 || len(page.Items) != 1 || page.More || page.Items[0].MeasuredQuantity != nil || page.Items[0].OrderId != 10 {
				t.Fatal("legacy pagination exposed a measured line")
			}
		}
	}
}

func TestMeasuredEvidenceRejectsCorruptSnapshot(t *testing.T) {
	for _, mutate := range []func(map[string]any){
		func(row map[string]any) { row["orderTotalMinor"] = 501 },
		func(row map[string]any) { row["soldQuantity"] = 2 },
		func(row map[string]any) { row["measuredQuantity"] = nil },
		func(row map[string]any) { row["currency"] = "USD" },
	} {
		row := measuredEvidenceRow(19)
		mutate(row)
		raw, _ := json.Marshal(map[string]any{"items": []any{row}, "more": false})
		if _, ok := parseMeasuredReturnPage(raw, false); ok {
			t.Fatalf("accepted corrupt measured evidence: %s", raw)
		}
	}
}
