package geography

import (
	"net/http/httptest"
	"testing"
)

func TestParseRevisionAcceptsOnlyCanonicalPositiveInt64(t *testing.T) {
	for _, raw := range []string{"1", "42", "9007199254740991", "9223372036854775807"} {
		t.Run("valid_"+raw, func(t *testing.T) {
			got, ok := parseRevision(raw)
			if !ok || got <= 0 {
				t.Fatalf("parseRevision(%q) = %d, %v", raw, got, ok)
			}
		})
	}
	for _, value := range []any{"", "0", "01", "+1", " 1", "9223372036854775808", 1, nil} {
		t.Run("invalid", func(t *testing.T) {
			if got, ok := parseRevision(value); ok {
				t.Fatalf("parseRevision(%v) = %d, true", value, got)
			}
		})
	}
}

func TestWriteMutationErrorPreservesConflictMeaning(t *testing.T) {
	for _, tc := range []struct {
		code int64
		want int
	}{{-1, 400}, {-2, 403}, {-3, 409}, {-4, 409}, {0, 404}} {
		recorder := httptest.NewRecorder()
		writeMutationError(recorder, tc.code)
		if recorder.Code != tc.want {
			t.Errorf("writeMutationError(%d) status = %d, want %d", tc.code, recorder.Code, tc.want)
		}
	}
}

func TestValidCountryCodeRequiresTwoUppercaseAsciiLetters(t *testing.T) {
	for _, value := range []string{"YE", "US", "ZZ"} {
		if !validCountryCode(value) {
			t.Errorf("validCountryCode(%q) = false", value)
		}
	}
	for _, value := range []string{"", "ye", "Y", "YEA", "1E", "ÉY", " Y"} {
		if validCountryCode(value) {
			t.Errorf("validCountryCode(%q) = true", value)
		}
	}
}
