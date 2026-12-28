package fulfillment

import (
	"testing"
	"time"
)

func TestCaptainShiftValidationHelpers(t *testing.T) {
	base := time.Date(2026, 12, 28, 8, 0, 0, 0, time.UTC)
	if !validShiftWindow(base, base.Add(8*time.Hour)) {
		t.Fatal("expected 8h shift window to be valid")
	}
	if validShiftWindow(base, base) || validShiftWindow(base, base.Add(17*time.Hour)) {
		t.Fatal("expected zero or >16h shift window to be rejected")
	}
	if note, ok := validShiftNote("  وردية الصباح  "); !ok || note != "وردية الصباح" {
		t.Fatalf("unexpected note: %q %v", note, ok)
	}
	if _, ok := validShiftNote("bad\x00note"); ok {
		t.Fatal("expected control character note to be rejected")
	}
}
