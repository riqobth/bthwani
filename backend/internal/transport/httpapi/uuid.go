package httpapi

import "github.com/google/uuid"

// ParseCanonicalUUID accepts only the lowercase, hyphenated, non-zero wire form.
func ParseCanonicalUUID(value any) (uuid.UUID, bool) {
	raw, ok := value.(string)
	if !ok {
		return uuid.Nil, false
	}
	id, err := uuid.Parse(raw)
	return id, err == nil && id != uuid.Nil && id.String() == raw
}
