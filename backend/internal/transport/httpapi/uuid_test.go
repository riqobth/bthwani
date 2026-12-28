package httpapi

import (
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestParseCanonicalUUID(t *testing.T) {
	valid := "123e4567-e89b-12d3-a456-426614174000"
	for _, tc := range []struct {
		name  string
		value any
		valid bool
	}{
		{"canonical", valid, true},
		{"uppercase", strings.ToUpper(valid), false},
		{"compact", strings.ReplaceAll(valid, "-", ""), false},
		{"urn", "urn:uuid:" + valid, false},
		{"nil", uuid.Nil.String(), false},
		{"invalid", "not-a-uuid", false},
		{"non-string", 1, false},
		{"null", nil, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			id, ok := ParseCanonicalUUID(tc.value)
			if ok != tc.valid || (ok && id.String() != valid) {
				t.Fatalf("ParseCanonicalUUID(%v) = %s, %v", tc.value, id, ok)
			}
		})
	}
}

func TestParseNonNilUUID(t *testing.T) {
	valid := "123e4567-e89b-12d3-a456-426614174000"
	for _, tc := range []struct {
		value any
		valid bool
	}{
		{valid, true}, {strings.ToUpper(valid), true},
		{strings.ReplaceAll(valid, "-", ""), false}, {"urn:uuid:" + valid, false},
		{uuid.Nil.String(), false}, {nil, false}, {1, false},
	} {
		id, ok := ParseNonNilUUID(tc.value)
		if ok != tc.valid || (ok && id.String() != valid) {
			t.Fatalf("ParseNonNilUUID(%v) = %s, %v", tc.value, id, ok)
		}
	}
}
