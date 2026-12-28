package inventory

import (
	"testing"

	"github.com/jackc/pgx/v5/pgtype"
)

func TestCountReasonRequiresBoundedText(t *testing.T) {
	for _, fields := range []map[string]any{
		nil, {}, {"reason": nil}, {"reason": ""}, {"reason": " padded "}, {"reason": "line\nbreak"},
	} {
		if _, ok := countReason(fields); ok {
			t.Fatalf("accepted invalid reason: %#v", fields)
		}
	}
	reason, ok := countReason(map[string]any{"reason": "Count difference"})
	if !ok || !reason.Valid || reason.String != "Count difference" {
		t.Fatal("valid reason rejected")
	}
}

func TestCountEvidenceRequiresApprovalAndExactDifference(t *testing.T) {
	reason := pgtype.Text{String: "Count difference", Valid: true}
	if !validCountEvidence(reason, reason.String, "-2", "42", 7, 8, 1) {
		t.Fatal("valid count evidence rejected")
	}
	if validCountEvidence(reason, reason.String, "-2", "", 7, 8, 1) ||
		validCountEvidence(reason, reason.String, "-1", "42", 7, 8, 1) ||
		validCountEvidence(pgtype.Text{}, "", "", "", 0, 0, 0) {
		t.Fatal("incomplete or inconsistent evidence accepted")
	}
}
