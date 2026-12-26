package merchants

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"net/http/httptest"
	"testing"
)

func TestDecodeStoreMedia(t *testing.T) {
	picture := image.NewNRGBA(image.Rect(0, 0, 16, 16))
	picture.Set(1, 1, color.NRGBA{R: 200, A: 128})
	var logo, cover bytes.Buffer
	if err := png.Encode(&logo, picture); err != nil {
		t.Fatal(err)
	}
	if err := jpeg.Encode(&cover, picture, nil); err != nil {
		t.Fatal(err)
	}
	encode := func(data []byte) string { return base64.StdEncoding.EncodeToString(data) }
	upload := func(kind string, data []byte) map[string]any {
		return map[string]any{
			"revision": "0", "command": "upload", "kind": kind, "alt": "صورة", "rightsReference": "fixture",
			"rightsConfirmed": true, "base64": encode(data),
		}
	}
	decode := func(value any) (storeMediaInput, bool) {
		raw, err := json.Marshal(value)
		if err != nil {
			t.Fatal(err)
		}
		return decodeStoreMedia(httptest.NewRequest("POST", "/stores/1/media", bytes.NewReader(raw)))
	}
	for _, tc := range []struct {
		kind string
		data []byte
	}{{"logo", logo.Bytes()}, {"cover", cover.Bytes()}, {"cover", logo.Bytes()}} {
		result, ok := decode(upload(tc.kind, tc.data))
		if !ok || len(result.image) == 0 || result.command != "upload" {
			t.Fatalf("valid %s rejected", tc.kind)
		}
	}
	for _, mutate := range []func(map[string]any){
		func(v map[string]any) { v["rightsConfirmed"] = false },
		func(v map[string]any) { v["alt"] = " " },
		func(v map[string]any) { v["kind"] = "other" },
		func(v map[string]any) { v["base64"] = "not base64" },
		func(v map[string]any) { v["base64"] = encode(cover.Bytes()) },
		func(v map[string]any) { v["revision"] = "01" },
		func(v map[string]any) { v["restoreRevision"] = "1" },
	} {
		input := upload("logo", logo.Bytes())
		mutate(input)
		if _, ok := decode(input); ok {
			t.Fatal("invalid upload accepted")
		}
	}
	for _, input := range []map[string]any{
		{"revision": "0", "command": "submit"},
		{"revision": "1", "command": "remove", "kind": "cover"},
		{"revision": "2", "command": "restore", "restoreRevision": "1"},
	} {
		if _, ok := decode(input); !ok {
			t.Fatalf("valid command %v rejected", input["command"])
		}
	}
}
