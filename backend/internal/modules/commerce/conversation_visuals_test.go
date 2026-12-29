package commerce

import (
	"bytes"
	"context"
	"encoding/base64"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"testing"
)

func TestPrepareConversationVisual(t *testing.T) {
	img := image.NewRGBA(image.Rect(0, 0, 2, 2))
	img.Set(0, 0, color.RGBA{R: 255, A: 255})
	var pngData, jpegData bytes.Buffer
	if err := png.Encode(&pngData, img); err != nil {
		t.Fatal(err)
	}
	if err := jpeg.Encode(&jpegData, img, nil); err != nil {
		t.Fatal(err)
	}
	// A JPEG application segment containing private metadata.
	secret := []byte("private-location")
	original := jpegData.Bytes()
	withMetadata := append([]byte{}, original[:2]...)
	withMetadata = append(withMetadata, 0xff, 0xe1, 0, byte(len(secret)+2))
	withMetadata = append(withMetadata, secret...)
	withMetadata = append(withMetadata, original[2:]...)
	for _, tc := range []struct {
		media string
		data  []byte
	}{{"image/png", pngData.Bytes()}, {"image/jpeg", withMetadata}} {
		encoded := base64.StdEncoding.EncodeToString(tc.data)
		media, clean, err := prepareConversationVisual(context.Background(), tc.media, encoded)
		if err != nil || media != "image/jpeg" || bytes.Contains(clean, secret) {
			t.Fatalf("sanitize %s failed", tc.media)
		}
		if _, err := jpeg.Decode(bytes.NewReader(clean)); err != nil {
			t.Fatalf("invalid canonical image: %v", err)
		}
		_, again, err := prepareConversationVisual(context.Background(), tc.media, encoded)
		if err != nil || !bytes.Equal(clean, again) {
			t.Fatalf("non-deterministic canonical image for %s", tc.media)
		}
	}
	for _, tc := range []struct{ media, encoded string }{
		{"image/jpeg", base64.StdEncoding.EncodeToString(pngData.Bytes())},
		{"image/png", base64.StdEncoding.EncodeToString(withMetadata)},
		{"image/png", "not base64"},
		{"image/png", base64.StdEncoding.EncodeToString(make([]byte, conversationVisualLimit+1))},
		{"video/mp4", base64.StdEncoding.EncodeToString(pngData.Bytes())},
	} {
		if _, _, err := prepareConversationVisual(context.Background(), tc.media, tc.encoded); err == nil {
			t.Errorf("accepted invalid %s", tc.media)
		}
	}
}

func TestConversationVisualFieldsRejectMixedAndMismatchedInputs(t *testing.T) {
	for _, fields := range []map[string]any{
		{"visualType": "image/png"},
		{"visualBase64": "AA=="},
		{"visualType": "image/png", "visualBase64": "AA==", "audioType": "audio/mp4"},
		{"visualType": "video/mp4", "visualBase64": "AA==", "documentBase64": "AA=="},
	} {
		_, _, found, err := conversationVisualFields(context.Background(), fields, "صورة")
		if !found || err == nil {
			t.Fatal("accepted incomplete or mixed visual")
		}
	}
}
