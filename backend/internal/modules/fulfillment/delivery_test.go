package fulfillment

import (
	"strings"
	"testing"
)

func TestDecodeAvailability(t *testing.T) {
	for _, raw := range []string{`{"revision":"1","minutes":0}`, `{"revision":"1","minutes":1440}`} {
		if _, _, ok := decodeAvailability(strings.NewReader(raw)); !ok {
			t.Errorf("rejected %s", raw)
		}
	}
	for _, raw := range []string{`{"revision":"01","minutes":1}`, `{"revision":"1","minutes":-1}`, `{"revision":"1","minutes":1441}`, `{"revision":"1","minutes":1.5}`, `{"revision":"1","minutes":0,"minutes":1}`, `{"revision":"1","minutes":30,"personId":2}`} {
		if _, _, ok := decodeAvailability(strings.NewReader(raw)); ok {
			t.Errorf("accepted %s", raw)
		}
	}
}
