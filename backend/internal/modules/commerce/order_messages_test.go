package commerce

import "testing"

func TestMessageBodyValidation(t *testing.T) {
	for _, body := range []string{"مرحبا", "hello world", string(make([]byte, 1001)), " text", "text ", "\ufefftext", "line\nbreak", "\x00", "\x7f", string([]byte{0xff})} {
		want := body == "مرحبا" || body == "hello world"
		if validMessageBody(body) != want {
			t.Errorf("unexpected validity for %q", body)
		}
	}
}
