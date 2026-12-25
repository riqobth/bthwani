package shopping

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

type purchaseWriter struct {
	stubWriter
	calls           int
	command         uuid.UUID
	outcome         PurchaseOutcome
	ref, diagnostic *string
}

func (w *purchaseWriter) BeginPurchase(_ context.Context, _ uuid.UUID, _ int64, _ int64, command uuid.UUID) (int64, error) {
	w.calls++
	w.command = command
	return w.nextRev, w.err
}
func (w *purchaseWriter) RecordPurchaseOutcome(_ context.Context, _ uuid.UUID, _ int64, _ int64, command uuid.UUID, outcome PurchaseOutcome, ref, diagnostic *string) (int64, error) {
	w.calls++
	w.command = command
	w.outcome = outcome
	w.ref = ref
	w.diagnostic = diagnostic
	return w.nextRev, w.err
}

func TestPurchaseHandlersRequireBoundEvidence(t *testing.T) {
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return uuid.New(), true }
	writer := &purchaseWriter{stubWriter: stubWriter{nextRev: 5}}
	h := NewHandler(stubReader{}, allow).WithOperator(allow).WithWriter(writer)
	key := "c0000000-0000-4000-8000-000000000011"
	cases := []struct {
		body   string
		status int
	}{
		{`{"revision":4,"commandId":"` + key + `","outcome":"confirmed"}`, 400},
		{`{"revision":4,"commandId":"` + key + `","outcome":"unknown","externalRef":"PO","diagnosticCode":"timeout"}`, 400},
		{`{"revision":4,"commandId":"` + key + `","outcome":"failed"}`, 400},
		{`{"revision":4,"revision":5,"commandId":"` + key + `","outcome":"unknown","diagnosticCode":"timeout"}`, 400},
		{`{"revision":4,"commandId":"00000000-0000-0000-0000-000000000000","outcome":"unknown","diagnosticCode":"timeout"}`, 400},
		{`{"revision":4,"commandId":"` + key + `","outcome":"unknown","diagnosticCode":"timeout"}`, 200},
	}
	for _, tc := range cases {
		rec := httptest.NewRecorder()
		h.HandlePurchaseOutcome(rec, httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tc.body)), 7)
		if rec.Code != tc.status || rec.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("status %d, body %s, want %d", rec.Code, rec.Body.String(), tc.status)
		}
	}
	if writer.calls != 1 || writer.command.String() != key || writer.outcome != OutcomeUnknown || writer.diagnostic == nil || *writer.diagnostic != "timeout" {
		t.Fatalf("unexpected writer calls: %+v", writer)
	}
	rec := httptest.NewRecorder()
	h.HandleBeginPurchase(rec, httptest.NewRequest(http.MethodPost, "/", strings.NewReader(`{"revision":4,"commandId":"`+key+`"}`)), 7)
	if rec.Code != 200 || writer.calls != 2 || !strings.Contains(rec.Body.String(), `"state":"purchasing"`) {
		t.Fatalf("begin: %d %s", rec.Code, rec.Body.String())
	}
	rec = httptest.NewRecorder()
	h.HandleOperatorPurchase(rec, httptest.NewRequest(http.MethodGet, "/", nil), 7)
	if rec.Code != 404 {
		t.Fatalf("missing intent: %d", rec.Code)
	}
}
