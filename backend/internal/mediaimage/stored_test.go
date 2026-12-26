package mediaimage

import (
	"bytes"
	"image"
	"image/png"
	"testing"
)

func TestStoredMediaRequiresSanitizedRaster(t *testing.T) {
	var input bytes.Buffer
	if err := png.Encode(&input, image.NewNRGBA(image.Rect(0, 0, 4, 4))); err != nil {
		t.Fatal(err)
	}
	logo, ok := SanitizeIcon(input.Bytes())
	if !ok || !ValidStored(logo, true) {
		t.Fatal("sanitized logo rejected")
	}
	cover, ok := Sanitize(input.Bytes())
	if !ok || !ValidStored(cover, false) {
		t.Fatal("sanitized cover rejected")
	}
	for _, value := range [][]byte{
		[]byte("\x89PNG\r\n\x1a\ninvalid bytes"),
		append(append([]byte{}, logo...), 0),
	} {
		if ValidStored(value, true) {
			t.Fatal("invalid logo accepted")
		}
	}
	withComment := append([]byte{0xff, 0xd8, 0xff, 0xfe, 0, 4, 'x', 'y'}, cover[2:]...)
	if ValidStored(withComment, false) || ValidStored(append(append([]byte{}, cover...), 0), false) {
		t.Fatal("JPEG metadata or trailing bytes accepted")
	}
}
