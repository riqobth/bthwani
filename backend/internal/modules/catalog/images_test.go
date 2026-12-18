package catalog

import (
	"bytes"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"testing"
)

func TestSanitizeCatalogImage(t *testing.T) {
	src := image.NewNRGBA(image.Rect(0, 0, 4, 4))
	src.Set(0, 0, color.NRGBA{R: 255, A: 255})
	var pngData bytes.Buffer
	if err := png.Encode(&pngData, src); err != nil {
		t.Fatal(err)
	}
	result, ok := sanitizeCatalogImage(pngData.Bytes())
	if !ok || !bytes.HasPrefix(result, []byte{0xff, 0xd8, 0xff}) {
		t.Fatal("PNG was not converted to JPEG")
	}
	decoded, err := jpeg.Decode(bytes.NewReader(result))
	if err != nil || decoded.Bounds().Dx() != 4 {
		t.Fatal("invalid JPEG")
	}
	if digestImage(result) == "" || digestImage(nil) != "" {
		t.Fatal("invalid digest")
	}
	if _, ok := sanitizeCatalogImage([]byte("not an image at all")); ok {
		t.Fatal("accepted invalid image")
	}
	if _, ok := sanitizeCatalogImage(make([]byte, maxCatalogImage+1)); ok {
		t.Fatal("accepted oversized image")
	}
	var wide bytes.Buffer
	if err := png.Encode(&wide, image.NewGray(image.Rect(0, 0, 2049, 1))); err != nil {
		t.Fatal(err)
	}
	if _, ok := sanitizeCatalogImage(wide.Bytes()); ok {
		t.Fatal("accepted oversized dimensions")
	}
}
