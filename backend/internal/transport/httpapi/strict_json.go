package httpapi

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"unicode"
	"unicode/utf8"
)

// ReadJSONObject checks the media type, size and unique keys at every depth.
func ReadJSONObject(r *http.Request, limit int) ([]byte, bool) {
	if r.Body == nil || limit < 1 || !ValidJSONContentType(r) {
		return nil, false
	}
	return readStrictJSONObject(r.Body, limit)
}

// DecodeJSONBody also rejects fields absent from the destination type.
func DecodeJSONBody(r *http.Request, limit int, dst any) bool {
	raw, ok := ReadJSONObject(r, limit)
	if !ok {
		return false
	}
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	return decoder.Decode(dst) == nil
}

func readStrictJSONObject(body io.Reader, limit int) ([]byte, bool) {
	raw, err := io.ReadAll(io.LimitReader(body, int64(limit)+1))
	trimmed := bytes.TrimSpace(raw)
	if err != nil || len(raw) > limit || !utf8.Valid(raw) || len(trimmed) == 0 || trimmed[0] != '{' {
		return nil, false
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.UseNumber()
	if !uniqueJSONValue(dec, 0) {
		return nil, false
	}
	if _, err := dec.Token(); err != io.EOF {
		return nil, false
	}
	return raw, true
}

// DecodeStrictObjectFieldsWithOptional rejects repeated keys at every depth.
// This is used for reviewed evidence whose nested fields form part of a proof.
func DecodeStrictObjectFieldsWithOptional(body io.Reader, limit int, required, optional []string) (map[string]any, bool) {
	raw, ok := readStrictJSONObject(body, limit)
	if !ok {
		return nil, false
	}
	return DecodeObjectFieldsWithOptional(bytes.NewReader(raw), limit, required, optional)
}

func uniqueJSONValue(dec *json.Decoder, depth int) bool {
	if depth > 64 {
		return false
	}
	token, err := dec.Token()
	if err != nil {
		return false
	}
	delim, compound := token.(json.Delim)
	if !compound {
		return true
	}
	switch delim {
	case '{':
		seen := make(map[string]struct{})
		for dec.More() {
			key, err := dec.Token()
			name, ok := key.(string)
			if err != nil || !ok {
				return false
			}
			// encoding/json matches struct fields without regard to case.
			// Reject aliases of the same field as well as identical keys.
			name = foldJSONKey(name)
			if _, duplicate := seen[name]; duplicate {
				return false
			}
			seen[name] = struct{}{}
			if !uniqueJSONValue(dec, depth+1) {
				return false
			}
		}
	case '[':
		for dec.More() {
			if !uniqueJSONValue(dec, depth+1) {
				return false
			}
		}
	default:
		return false
	}
	end, err := dec.Token()
	return err == nil && (delim == '{' && end == json.Delim('}') || delim == '[' && end == json.Delim(']'))
}

func foldJSONKey(name string) string {
	return strings.Map(func(r rune) rune {
		for next := unicode.SimpleFold(r); next > r; next = unicode.SimpleFold(r) {
			r = next
		}
		return r
	}, name)
}
