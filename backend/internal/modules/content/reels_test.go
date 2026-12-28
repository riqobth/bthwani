package content

import "testing"

func TestValidMP4(t *testing.T) {
	valid := []byte{0x00, 0x00, 0x00, 0x18, 'f', 't', 'y', 'p', 'i', 's', 'o', 'm', 0x00, 0x00, 0x02, 0x00}
	if !isValidMP4(valid) {
		t.Fatalf("expected minimal ftyp MP4 header to be valid")
	}
	if isValidMP4([]byte("not an mp4 file at all")) {
		t.Fatalf("expected non-MP4 payload to be rejected")
	}
	if isValidMP4([]byte{0, 0, 0, 8, 'f', 't', 'y', 'p'}) {
		t.Fatalf("expected too-short MP4 payload to be rejected")
	}
}

func TestValidReelEnumsAndText(t *testing.T) {
	if !validReelTargetType("store") || !validReelTargetType("product") || !validReelTargetType("offer") || validReelTargetType("user") {
		t.Fatalf("unexpected target type validation")
	}
	if !validReelReviewAction("publish") || !validReelReviewAction("take_down") || validReelReviewAction("delete") {
		t.Fatalf("unexpected review action validation")
	}
	if got, ok := validReelText("  عرض جديد  ", 2, 120); !ok || got != "عرض جديد" {
		t.Fatalf("expected trimmed Arabic title, got %q %v", got, ok)
	}
	if _, ok := validReelText("x\x00y", 2, 120); ok {
		t.Fatalf("expected control char to fail")
	}
}
