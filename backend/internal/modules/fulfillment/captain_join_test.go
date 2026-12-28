package fulfillment

import "testing"

func TestValidJoinText(t *testing.T) {
	if got, ok := validJoinText("  أحمد علي  ", 2, 120); !ok || got != "أحمد علي" {
		t.Fatalf("expected trimmed Arabic name, got %q %v", got, ok)
	}
	if _, ok := validJoinText("أ", 2, 120); ok {
		t.Fatalf("expected too-short text to fail")
	}
	if _, ok := validJoinText("bad\x00name", 2, 120); ok {
		t.Fatalf("expected control char to fail")
	}
	if got, ok := validJoinText("   ", 0, 300); !ok || got != "" {
		t.Fatalf("expected optional empty note to pass, got %q %v", got, ok)
	}
}

func TestValidJoinEnums(t *testing.T) {
	if !validJoinVehicleType("motorcycle") || validJoinVehicleType("spaceship") {
		t.Fatalf("unexpected vehicle type validation")
	}
	if !validJoinStatus("eligible_for_onboarding") || validJoinStatus("active") {
		t.Fatalf("unexpected status validation")
	}
	if !validJoinChannel("whatsapp") || validJoinChannel("email") {
		t.Fatalf("unexpected channel validation")
	}
	if !validJoinOutcome("callback_requested") || validJoinOutcome("blocked") {
		t.Fatalf("unexpected outcome validation")
	}
	if !validJoinDecision("rejected") || validJoinDecision("new") {
		t.Fatalf("unexpected decision validation")
	}
}
