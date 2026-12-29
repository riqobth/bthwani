package mediavideo

import "encoding/binary"

// mp4Boxes walks a bounded ISO BMFF box sequence. A malformed length rejects
// the whole sequence, including boxes whose declared size exceeds the input.
func mp4Boxes(data []byte, visit func(string, []byte)) bool {
	for len(data) > 0 {
		if len(data) < 8 {
			return false
		}
		size := uint64(binary.BigEndian.Uint32(data[:4]))
		header := uint64(8)
		if size == 1 {
			if len(data) < 16 {
				return false
			}
			size, header = binary.BigEndian.Uint64(data[8:16]), 16
		} else if size == 0 {
			size = uint64(len(data))
		}
		if size < header || size > uint64(len(data)) {
			return false
		}
		visit(string(data[4:8]), data[header:size])
		data = data[size:]
	}
	return true
}

// ValidMP4 checks the ISO BMFF structure and requires a video track. The caller
// supplies the byte limit for its own use case. It does not decode video frames.
func ValidMP4(data []byte, maxBytes int) bool {
	if len(data) < 16 || len(data) > maxBytes || string(data[4:8]) != "ftyp" {
		return false
	}
	var fileType, mediaData, videoTrack bool
	valid := true
	walk := func(data []byte, visit func(string, []byte)) {
		if !mp4Boxes(data, visit) {
			valid = false
		}
	}
	walk(data, func(kind string, body []byte) {
		switch kind {
		case "ftyp":
			fileType = len(body) >= 8 && len(body)%4 == 0
		case "mdat":
			mediaData = mediaData || len(body) > 0
		case "moov":
			walk(body, func(kind string, body []byte) {
				if kind != "trak" {
					return
				}
				walk(body, func(kind string, body []byte) {
					if kind != "mdia" {
						return
					}
					walk(body, func(kind string, body []byte) {
						if kind == "hdlr" && len(body) >= 12 && string(body[8:12]) == "vide" {
							videoTrack = true
						}
					})
				})
			})
		}
	})
	return valid && fileType && mediaData && videoTrack
}
