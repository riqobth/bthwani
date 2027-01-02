package httpapi

import (
	"bytes"
	"encoding/json"
	"io"
	"mime"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"
)

// Request syntax helpers shared by the HTTP adapters. Domain-specific bounds
// and authorization remain with their respective owners.

func DecodeObjectFields(body io.Reader, limit int, names ...string) (map[string]any, bool) {
	return decodeObjectFields(body, limit, names, nil, nil, true)
}

// DecodeObjectFieldsWithOptional accepts every required field and any subset
// of the listed optional fields while retaining the same strict JSON checks.
func DecodeObjectFieldsWithOptional(body io.Reader, limit int, required, optional []string) (map[string]any, bool) {
	return decodeObjectFields(body, limit, required, optional, nil, false)
}

// DecodeNullableObjectFields permits null only for explicitly named required fields.
func DecodeNullableObjectFields(body io.Reader, limit int, nullable []string, names ...string) (map[string]any, bool) {
	return decodeObjectFields(body, limit, names, nil, nullable, true)
}

func DecodeObjectFieldsWithOptionalNullable(body io.Reader, limit int, required, optional, nullable []string) (map[string]any, bool) {
	return decodeObjectFields(body, limit, required, optional, nullable, false)
}

func decodeObjectFields(body io.Reader, limit int, required, optional, nullable []string, exact bool) (map[string]any, bool) {
	raw, err := io.ReadAll(io.LimitReader(body, int64(limit)+1))
	if err != nil || len(raw) > limit || !utf8.Valid(raw) {
		return nil, false
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.UseNumber()
	if token, err := dec.Token(); err != nil || token != json.Delim('{') {
		return nil, false
	}
	fields := make(map[string]any, len(required)+len(optional))
	allowed := append(append([]string(nil), required...), optional...)
	for dec.More() {
		key, err := dec.Token()
		k, valid := key.(string)
		if err != nil || !valid || !slices.Contains(allowed, k) {
			return nil, false
		}
		if _, exists := fields[k]; exists {
			return nil, false
		}
		var val any
		if dec.Decode(&val) != nil || (val == nil && !slices.Contains(nullable, k)) {
			return nil, false
		}
		fields[k] = val
	}
	if token, err := dec.Token(); err != nil || token != json.Delim('}') {
		return nil, false
	}
	if _, err := dec.Token(); err != io.EOF {
		return nil, false
	}
	for _, name := range required {
		if _, ok := fields[name]; !ok {
			return nil, false
		}
	}
	if exact && len(fields) != len(required) {
		return nil, false
	}
	return fields, true
}

func isCanonicalDigits(s string) bool {
	if s == "" {
		return false
	}
	if len(s) > 1 && s[0] == '0' {
		return false
	}
	for i := 0; i < len(s); i++ {
		if s[i] < '0' || s[i] > '9' {
			return false
		}
	}
	return true
}

func ParseStrictInt64(v any, minVal, maxVal int64) (int64, bool) {
	n, ok := v.(json.Number)
	if !ok {
		return 0, false
	}
	raw := n.String()
	if !isCanonicalDigits(raw) {
		return 0, false
	}
	parsed, err := strconv.ParseInt(raw, 10, 64)
	if err != nil || parsed < minVal || parsed > maxVal {
		return 0, false
	}
	return parsed, true
}

func ParseStrictInt32(v any, minVal, maxVal int32) (int32, bool) {
	n, ok := v.(json.Number)
	if !ok {
		return 0, false
	}
	raw := n.String()
	if !isCanonicalDigits(raw) {
		return 0, false
	}
	parsed, err := strconv.ParseInt(raw, 10, 32)
	if err != nil || parsed < int64(minVal) || parsed > int64(maxVal) {
		return 0, false
	}
	return int32(parsed), true
}

// ValidCurrencyCodeSyntax accepts ISO 4217 3-letter uppercase codes and
// the isolated Yemen regional currencies YER-SANAA and YER-ADEN.
func ValidCurrencyCodeSyntax(s string) bool {
	if s == "YER-SANAA" || s == "YER-ADEN" {
		return true
	}
	if len(s) != 3 {
		return false
	}
	for i := 0; i < 3; i++ {
		if s[i] < 'A' || s[i] > 'Z' {
			return false
		}
	}
	return true
}

func ValidSafeID(id int64) bool {
	return id >= 1 && id <= 9007199254740991
}

func ValidJSONContentType(r *http.Request) bool {
	media, _, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
	return err == nil && media == "application/json" && len(r.Header.Values("Content-Type")) == 1
}

func DecodeStringFields(body io.Reader, limit int, names ...string) (map[string]string, bool) {
	fields, ok := DecodeAllowedStringFields(body, limit, names...)
	return fields, ok && len(fields) == len(names)
}

func DecodeAllowedStringFields(body io.Reader, limit int, names ...string) (map[string]string, bool) {
	fields, ok := DecodeObjectFieldsWithOptional(body, limit, nil, names)
	if !ok {
		return nil, false
	}
	result := make(map[string]string, len(fields))
	for name, value := range fields {
		text, ok := value.(string)
		if !ok {
			return nil, false
		}
		result[name] = text
	}
	return result, true
}

func ValidTextField(value string, limit int) bool {
	return value == strings.TrimSpace(value) && utf8.RuneCountInString(value) <= limit &&
		strings.IndexFunc(value, unicode.IsControl) < 0 && !strings.ContainsRune(value, utf8.RuneError)
}

func DecodeRevisionAction[T interface {
	~string
	Valid() bool
}](body io.Reader) (T, int64, bool) {
	f, ok := DecodeStringFields(body, 4096, "action", "revision")
	if !ok {
		return "", 0, false
	}
	return ParseRevisionAction[T](f)
}

func ParseRevisionAction[T interface {
	~string
	Valid() bool
}](f map[string]string) (T, int64, bool) {
	action := T(f["action"])
	rev, err := strconv.ParseInt(f["revision"], 10, 64)
	if err != nil || rev < 1 || strconv.FormatInt(rev, 10) != f["revision"] || !action.Valid() {
		return "", 0, false
	}
	return action, rev, true
}

func DecodeSetCaptainStateInput(body io.Reader) (SetCaptainStateInput, bool) {
	fields, ok := DecodeObjectFieldsWithOptional(body, 1024, []string{"active"}, []string{"service", "rejectRequest"})
	if !ok {
		return SetCaptainStateInput{}, false
	}
	active, ok := fields["active"].(bool)
	if !ok {
		return SetCaptainStateInput{}, false
	}
	out := SetCaptainStateInput{Active: active}
	if raw, exists := fields["service"]; exists {
		value, ok := raw.(string)
		service := SetCaptainStateInputService(value)
		if !ok || !service.Valid() {
			return SetCaptainStateInput{}, false
		}
		out.Service = &service
	}
	if raw, exists := fields["rejectRequest"]; exists {
		v, ok := raw.(bool)
		if !ok {
			return SetCaptainStateInput{}, false
		}
		out.RejectRequest = &v
	}
	return out, true
}
