package mediaimage

import (
	"bytes"
	"image"
	"image/color"
	"image/png"
	"testing"
)

func iconFixture(t *testing.T, width, height int) []byte {
	t.Helper()
	img := image.NewNRGBA(image.Rect(0, 0, width, height))
	img.SetNRGBA(0, 0, color.NRGBA{R: 255, A: 128})
	var buf bytes.Buffer
	if err := png.Encode(&buf, img); err != nil {
		t.Fatal(err)
	}
	return buf.Bytes()
}

func TestSanitizeIcon(t *testing.T) {
	original := iconFixture(t, 2, 2)
	// Extra content after the PNG is discarded by the decoder and encoder.
	input := append(append([]byte(nil), original...), []byte("<script>extra</script>")...)
	clean, ok := SanitizeIcon(input)
	if !ok || bytes.Contains(clean, []byte("<script>")) {
		t.Fatal("valid PNG was rejected or trailing content survived")
	}
	img, err := png.Decode(bytes.NewReader(clean))
	if err != nil {
		t.Fatal(err)
	}
	_, _, _, alpha := img.At(0, 0).RGBA()
	if alpha != 32896 || img.Bounds().Dx() != 2 || img.Bounds().Dy() != 2 {
		t.Fatalf("dimensions or transparency changed: %v, %d", img.Bounds(), alpha)
	}
	again, ok := SanitizeIcon(clean)
	if !ok || !bytes.Equal(clean, again) {
		t.Fatal("sanitization is not deterministic")
	}
}

func TestRejectInvalidIcons(t *testing.T) {
	for _, input := range [][]byte{
		nil, []byte("<svg></svg>"), []byte("not a PNG image"),
		iconFixture(t, 513, 1), iconFixture(t, 1, 513),
		append(iconFixture(t, 1, 1), make([]byte, MaxIconUploadBytes)...),
	} {
		if _, ok := SanitizeIcon(input); ok {
			t.Fatalf("accepted invalid image of length %d", len(input))
		}
	}
}
