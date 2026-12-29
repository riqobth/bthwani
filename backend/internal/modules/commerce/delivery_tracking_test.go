package commerce

import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"testing"
)

func TestDeliveryTrackingHash(t *testing.T) {
	token := strings.Repeat("a1", 32)
	hash, ok := deliveryTrackingHash(token)
	digest := sha256.Sum256([]byte(token))
	if !ok || hash != hex.EncodeToString(digest[:]) || hash == token {
		t.Fatal("incorrect token fingerprint")
	}
	for _, v := range []any{nil, 123, "", token[:63], strings.ToUpper(token), strings.Repeat("z", 64), token + "/"} {
		if _, ok := deliveryTrackingHash(v); ok {
			t.Fatal("accepted invalid token")
		}
	}
}
