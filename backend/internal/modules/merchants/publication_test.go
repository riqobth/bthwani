package merchants

import (
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestStorePublicationTime(t *testing.T) {
	instant := time.Date(2026, 12, 26, 12, 30, 0, 123456000, time.FixedZone("Aden", 3*60*60))
	got, ok := storePublicationTime(pgtype.Timestamptz{Time: instant, Valid: true})
	if !ok || got == nil || !got.Equal(instant) || got.Location() != time.UTC {
		t.Fatalf("invalid publication time: %v, %v", got, ok)
	}
	for _, value := range []pgtype.Timestamptz{{}, {Valid: true}, {Valid: true, Time: instant, InfinityModifier: pgtype.Infinity}} {
		if _, ok := storePublicationTime(value); ok {
			t.Fatalf("accepted invalid publication time: %+v", value)
		}
	}
}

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

func TestDecodeDirectOnlyPublicationRejected(t *testing.T) {
	_, _, ok := decodeReviewDecision(strings.NewReader(`{"decision":"publish_direct","revision":"8","note":""}`))
	if ok {
		t.Fatal("separate direct-only publication must be rejected")
	}
}
