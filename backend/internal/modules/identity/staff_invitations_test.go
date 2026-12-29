package identity

import (
	"bytes"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"net/http/httptest"
	"testing"
)

func TestStaffTokenIsHashedBeforeSQL(t *testing.T) {
	secret := bytes.Repeat([]byte{42}, 32)
	token := base64.RawURLEncoding.EncodeToString(secret)
	request := httptest.NewRequest("POST", "/", bytes.NewBufferString(`{"token":"`+token+`"}`))
	request.Header.Set("Content-Type", "application/json")
	raw, ok := staffBody(request, "preview")
	if !ok {
		t.Fatal("valid token rejected")
	}
	var fields map[string]any
	if err := json.Unmarshal(raw, &fields); err != nil {
		t.Fatal(err)
	}
	digest := sha256.Sum256(secret)
	if fields["tokenHash"] != hex.EncodeToString(digest[:]) || fields["token"] != nil || bytes.Contains(raw, []byte(token)) {
		t.Fatal("token was not replaced with its digest")
	}
	for _, invalid := range []string{"", token + "=", token[:42], "!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"} {
		req := httptest.NewRequest("POST", "/", bytes.NewBufferString(`{"token":"`+invalid+`"}`))
		req.Header.Set("Content-Type", "application/json")
		if _, ok := staffBody(req, "preview"); ok {
			t.Fatal("invalid token accepted")
		}
	}
}
