package commerce

import "testing"

func TestOrderDocumentSignaturesAndBounds(t *testing.T) {
	for _, tc := range []struct {
		content []byte
		valid   bool
	}{
		{[]byte("%PDF-1.7 synthetic %%EOF"), true},
		{[]byte("%PDF-1.7 missing trailer"), false},
		{[]byte("not a PDF %%EOF"), false},
		{[]byte("%PDF-%%EOF"), false},
		{make([]byte, 1048577), false},
	} {
		if validOrderDocument(tc.content) != tc.valid {
			t.Errorf("unexpected validity for %d bytes", len(tc.content))
		}
	}
}

func TestMessageBodyValidation(t *testing.T) {
	for _, body := range []string{"مرحبا", "hello world", string(make([]byte, 1001)), " text", "text ", "\ufefftext", "line\nbreak", "\x00", "\x7f", string([]byte{0xff})} {
		want := body == "مرحبا" || body == "hello world"
		if validMessageBody(body) != want {
			t.Errorf("unexpected validity for %q", body)
		}
	}
}

func TestOrderAudioSignaturesAndBounds(t *testing.T) {
	mp4 := []byte{0, 0, 0, 24, 'f', 't', 'y', 'p', 'm', '4', 'a', ' '}
	webm := []byte{0x1a, 0x45, 0xdf, 0xa3, 1, 2, 3, 4, 5, 6, 7, 8}
	ogg := []byte("OggSxxxxOpusHead")
	for _, tc := range []struct {
		media string
		data  []byte
		valid bool
	}{
		{"audio/mp4", mp4, true}, {"audio/webm", webm, true}, {"audio/ogg", ogg, true},
		{"audio/mp4", webm, false}, {"audio/ogg", []byte("OggSxxxxxxxx"), false},
		{"audio/mp4", mp4[:8], false}, {"audio/mp4", make([]byte, 1048577), false},
		{"text/plain", mp4, false},
	} {
		if validOrderAudio(tc.media, tc.data) != tc.valid {
			t.Errorf("unexpected validity for %s, %d bytes", tc.media, len(tc.data))
		}
	}
}
