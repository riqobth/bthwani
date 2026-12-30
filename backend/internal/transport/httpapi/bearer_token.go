package httpapi

import (
	"crypto/sha256"
	"encoding/hex"
)

// BearerTokenHash validates a 32-byte lowercase hexadecimal bearer token.
func BearerTokenHash(value any) (string, bool) {
	s, ok := value.(string)
	if !ok || len(s) != 64 {
		return "", false
	}
	raw, err := hex.DecodeString(s)
	if err != nil || hex.EncodeToString(raw) != s {
		return "", false
	}
	digest := sha256.Sum256([]byte(s))
	return hex.EncodeToString(digest[:]), true
}
