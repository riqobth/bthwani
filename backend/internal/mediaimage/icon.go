package mediaimage

import (
	"bytes"
	"image"
	"image/draw"
	"image/png"
)

const MaxIconUploadBytes = 512 * 1024
const MaxIconBytes = 1100000

// SanitizeIcon preserves transparency and strips ancillary PNG data by
// decoding into a fresh raster. Dimensions are checked before decoding.
func SanitizeIcon(data []byte) ([]byte, bool) {
	if len(data) < 16 || len(data) > MaxIconUploadBytes {
		return nil, false
	}
	cfg, err := png.DecodeConfig(bytes.NewReader(data))
	if err != nil || cfg.Width < 1 || cfg.Height < 1 || cfg.Width > 512 || cfg.Height > 512 {
		return nil, false
	}
	src, err := png.Decode(bytes.NewReader(data))
	if err != nil {
		return nil, false
	}
	dst := image.NewNRGBA(image.Rect(0, 0, cfg.Width, cfg.Height))
	draw.Draw(dst, dst.Bounds(), src, src.Bounds().Min, draw.Src)
	var out bytes.Buffer
	if png.Encode(&out, dst) != nil || out.Len() > MaxIconBytes {
		return nil, false
	}
	return out.Bytes(), true
}
