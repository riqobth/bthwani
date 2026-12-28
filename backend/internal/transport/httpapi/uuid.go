package httpapi

import "github.com/google/uuid"

// ParseNonNilUUID accepts the hyphenated wire form in either hex case.
func ParseNonNilUUID(value any) (uuid.UUID, bool) {
	raw, ok := value.(string)
	if !ok || len(raw) != 36 {
		return uuid.Nil, false
	}
	id, err := uuid.Parse(raw)
	return id, err == nil && id != uuid.Nil
}

// ParseCanonicalUUID accepts only the lowercase, hyphenated, non-zero wire form.
func ParseCanonicalUUID(value any) (uuid.UUID, bool) {
	id, valid := ParseNonNilUUID(value)
	raw, _ := value.(string)
	return id, valid && id.String() == raw
}
