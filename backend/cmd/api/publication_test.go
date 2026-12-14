package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDecodeReviewDecision(t *testing.T) {
	validCases := []struct {
		raw      string
		decision httpapi.StoreReviewDecisionDecision
		revision int64
		note     string
	}{
		{
			raw:      `{"decision":"publish","revision":"1","note":""}`,
			decision: httpapi.Publish,
			revision: 1,
			note:     "",
		},
		{
			raw:      `{"decision":"publish","revision":"42","note":"معتمد للنشر"}`,
			decision: httpapi.Publish,
			revision: 42,
			note:     "معتمد للنشر",
		},
		{
			raw:      `{"decision":"return_to_draft","revision":"3","note":"يرجى توضيح العنوان"}`,
			decision: httpapi.ReturnToDraft,
			revision: 3,
			note:     "يرجى توضيح العنوان",
		},
	}
	for _, tc := range validCases {
		got, rev, ok := decodeReviewDecision(strings.NewReader(tc.raw))
		if !ok || got.Decision != tc.decision || rev != tc.revision || got.Note != tc.note {
			t.Fatalf("valid payload rejected or mismatch: %q -> (%+v, %d, %v)", tc.raw, got, rev, ok)
		}
	}

	invalidCases := []string{
		`{}`,
		`{"decision":"publish","revision":"1","note":""}{}`,
		`{"decision":"publish","revision":"1","note":"","extra":"x"}`,
		`{"decision":"publish","decision":"publish","revision":"1","note":""}`,
		`{"decision":"approve","revision":"1","note":""}`,
		`{"decision":"return_to_draft","revision":"1","note":""}`,
		`{"decision":"return_to_draft","revision":"1","note":"   "}`,
		`{"decision":"publish","revision":"0","note":""}`,
		`{"decision":"publish","revision":"01","note":""}`,
		`{"decision":"publish","revision":"abc","note":""}`,
		`{"decision":"publish","revision":"1","note":"bad\u0000note"}`,
		`{"decision":"publish","revision":"1","note":"bad\ufffdnote"}`,
		`{"decision":"publish","revision":"1","note":" leading"}`,
		`{"decision":"publish","revision":"1","note":"` + strings.Repeat("ب", 241) + `"}`,
	}
	for _, raw := range invalidCases {
		if _, _, ok := decodeReviewDecision(strings.NewReader(raw)); ok {
			t.Errorf("invalid decision accepted: %q", raw)
		}
	}
}

func TestPublicAndOperatorBoundaryGuards(t *testing.T) {
	a := api{identityURL: "http://127.0.0.1:1", client: &http.Client{}}

	w := httptest.NewRecorder()
	a.GetPublishedStore(w, httptest.NewRequest(http.MethodGet, "/public/stores/0", nil), 0)
	assertRejection(t, w, http.StatusBadRequest, httpapi.InvalidInput)

	w = httptest.NewRecorder()
	a.GetPublishedStore(w, httptest.NewRequest(http.MethodGet, "/public/stores/9007199254740992", nil), 9007199254740992)
	assertRejection(t, w, http.StatusBadRequest, httpapi.InvalidInput)

	w = httptest.NewRecorder()
	a.ListStoreSubmissions(w, httptest.NewRequest(http.MethodGet, "/operator/store-submissions", nil))
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.DecideStoreSubmission(w, httptest.NewRequest(http.MethodPost, "/operator/store-submissions/1/decision", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
}
