package content

import (
	"encoding/binary"
	"os"
	"testing"
)

func TestValidMP4(t *testing.T) {
	actual, err := os.ReadFile("testdata/synthetic-video.mp4")
	if err != nil || !isValidMP4(actual) {
		t.Fatalf("expected synthetic MP4 to pass container validation: %v", err)
	}
	box := func(kind string, body []byte) []byte {
		result := make([]byte, 8, 8+len(body))
		binary.BigEndian.PutUint32(result[:4], uint32(8+len(body)))
		copy(result[4:], kind)
		return append(result, body...)
	}
	fileType := box("ftyp", []byte("isom\x00\x00\x02\x00"))
	handler := box("hdlr", []byte("\x00\x00\x00\x00\x00\x00\x00\x00vide"))
	movie := box("moov", box("trak", box("mdia", handler)))
	media := box("mdat", []byte{1, 2, 3})
	valid := append(append(append([]byte{}, fileType...), movie...), media...)
	if !isValidMP4(valid) {
		t.Fatal("expected structurally valid video container")
	}
	for _, invalid := range [][]byte{
		fileType, append(append([]byte{}, fileType...), media...),
		append(append([]byte{}, fileType...), movie...), valid[:len(valid)-1],
		[]byte("not an mp4 file at all"),
	} {
		if isValidMP4(invalid) {
			t.Errorf("accepted incomplete video container: %x", invalid)
		}
	}
}

func TestValidReelEnumsAndText(t *testing.T) {
	if !validReelTargetType("store") || !validReelTargetType("product") || !validReelTargetType("offer") || !validReelTargetType("reservation_offer") || validReelTargetType("user") {
		t.Fatalf("unexpected target type validation")
	}
	if validMerchantReelTargetType("reservation_offer") || !validMerchantReelTargetType("store") {
		t.Fatalf("unexpected Merchant target type validation")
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
