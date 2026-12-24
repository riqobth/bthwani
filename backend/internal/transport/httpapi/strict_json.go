package httpapi

import (
	"bytes"
	"encoding/json"
	"io"
)

// DecodeStrictObjectFieldsWithOptional rejects repeated keys at every depth.
// This is used for reviewed evidence whose nested fields form part of a proof.
func DecodeStrictObjectFieldsWithOptional(body io.Reader, limit int, required, optional []string) (map[string]any, bool) {
	raw, err := io.ReadAll(io.LimitReader(body, int64(limit)+1))
	if err != nil || len(raw) > limit {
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
