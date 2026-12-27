package mediaimage

import (
	"bytes"
	"image"
	"image/draw"
	"image/png"
)

// ValidStored accepts the bounded, metadata-free formats produced by the
// corresponding sanitizers. It also decodes the complete raster.
func ValidStored(data []byte, logo bool) bool {
	if logo {
		if len(data) < 16 || len(data) > MaxIconBytes {
			return false
		}
		cfg, err := png.DecodeConfig(bytes.NewReader(data))
		if err != nil || cfg.Width < 1 || cfg.Height < 1 || cfg.Width > 512 || cfg.Height > 512 {
			return false
		}
		src, err := png.Decode(bytes.NewReader(data))
		if err != nil {
			return false
		}
		dst := image.NewNRGBA(image.Rect(0, 0, cfg.Width, cfg.Height))
		draw.Draw(dst, dst.Bounds(), src, src.Bounds().Min, draw.Src)
		var canonical bytes.Buffer
		return png.Encode(&canonical, dst) == nil && bytes.Equal(data, canonical.Bytes())
	}
	if len(data) < 16 || len(data) > MaxBytes || !canonicalJPEGMarkers(data) {
		return false
	}
	cfg, format, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil || format != "jpeg" || cfg.Width < 1 || cfg.Height < 1 ||
		cfg.Width > 2048 || cfg.Height > 2048 || cfg.Width*cfg.Height > 4_000_000 {
		return false
	}
	_, format, err = image.Decode(bytes.NewReader(data))
	return err == nil && format == "jpeg"
}

// The Go JPEG encoder emits only quantization, frame, Huffman and scan
// segments. Reject application metadata, comments and trailing data.
func canonicalJPEGMarkers(data []byte) bool {
	if len(data) < 4 || data[0] != 0xff || data[1] != 0xd8 {
		return false
	}
	for i := 2; i < len(data); {
		if data[i] != 0xff {
			return false
		}
		for i < len(data) && data[i] == 0xff {
			i++
		}
		if i >= len(data) {
			return false
		}
		marker := data[i]
		i++
		if marker == 0xd9 {
			return i == len(data)
		}
		if marker != 0xdb && marker != 0xc0 && marker != 0xc4 && marker != 0xda {
			return false
		}
		if i+2 > len(data) {
			return false
		}
		n := int(data[i])<<8 | int(data[i+1])
		if n < 2 || i+n > len(data) {
			return false
		}
		i += n
		if marker == 0xda {
			for i < len(data) {
				if data[i] != 0xff {
					i++
					continue
				}
				if i+1 >= len(data) {
					return false
				}
				if data[i+1] == 0x00 || (data[i+1] >= 0xd0 && data[i+1] <= 0xd7) {
					i += 2
					continue
				}
				break
			}
		}
	}
	return false
}
