package mediavideo

import (
	"encoding/binary"
	"testing"
)

func box(kind string, body []byte) []byte {
	result := make([]byte, 8, 8+len(body))
	binary.BigEndian.PutUint32(result[:4], uint32(8+len(body)))
	copy(result[4:], kind)
	return append(result, body...)
}

func TestValidMP4(t *testing.T) {
	fileType := box("ftyp", []byte("isom\x00\x00\x02\x00"))
	video := box("hdlr", []byte("\x00\x00\x00\x00\x00\x00\x00\x00vide"))
	movie := box("moov", box("trak", box("mdia", video)))
	media := box("mdat", []byte{1, 2, 3})
	valid := append(append(append([]byte{}, fileType...), movie...), media...)
	if !ValidMP4(valid, len(valid)) || ValidMP4(valid, len(valid)-1) || ValidMP4(valid, 0) {
		t.Fatal("caller size limit not enforced")
	}
	audio := box("moov", box("trak", box("mdia", box("hdlr", []byte("\x00\x00\x00\x00\x00\x00\x00\x00soun")))))
	for _, data := range [][]byte{
		nil, fileType, append(append([]byte{}, fileType...), media...),
		valid[:len(valid)-1],
		append(append(append([]byte{}, fileType...), audio...), media...),
		append(append([]byte{}, valid...), 0),
	} {
		if ValidMP4(data, 1<<20) {
			t.Errorf("accepted invalid MP4: %x", data)
		}
	}
}

func TestMP4BoxesLengths(t *testing.T) {
	for _, data := range [][]byte{
		{0, 0, 0, 1, 'f', 't', 'y', 'p'},
		{0, 0, 0, 7, 'f', 't', 'y', 'p'},
		{0, 0, 0, 9, 'f', 't', 'y', 'p'},
		{0, 0, 0, 1, 'f', 't', 'y', 'p', 0, 0, 0, 0, 0, 0, 0, 15},
	} {
		if mp4Boxes(data, func(string, []byte) {}) {
			t.Errorf("accepted malformed box: %x", data)
		}
	}
	for _, data := range [][]byte{
		{0, 0, 0, 0, 'f', 'r', 'e', 'e', 1},
		{0, 0, 0, 1, 'f', 'r', 'e', 'e', 0, 0, 0, 0, 0, 0, 0, 17, 1},
	} {
		count := 0
		if !mp4Boxes(data, func(kind string, body []byte) {
			count++
			if kind != "free" || len(body) != 1 || body[0] != 1 {
				t.Errorf("unexpected box %q %x", kind, body)
			}
		}) || count != 1 {
			t.Errorf("rejected valid box: %x", data)
		}
	}
}
