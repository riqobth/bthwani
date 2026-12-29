package developer

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"io"
	"strings"
)

const WebhookSigningKeyEnv = "BTHWANI_DEVELOPER_WEBHOOK_KEY"

var (
	ErrWebhookSigningUnconfigured = errors.New("developer: webhook signing key unconfigured")
	ErrInvalidSigningKey          = errors.New("developer: invalid webhook signing key")
	ErrSecretDecryptFailed        = errors.New("developer: failed to decrypt signing secret")
)

// SecretCipher protects recoverable webhook signing secrets at rest using
// AES-256-GCM with a key supplied outside the repository and database.
type SecretCipher struct {
	aead cipher.AEAD
}

// NewSecretCipher constructs a SecretCipher from a 32-byte AES-256 key.
func NewSecretCipher(key []byte) (*SecretCipher, error) {
	if len(key) != 32 {
		return nil, ErrInvalidSigningKey
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	aead, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	return &SecretCipher{aead: aead}, nil
}

// NewSecretCipherFromBase64 decodes a base64-encoded 32-byte key.
// An empty value returns ErrWebhookSigningUnconfigured so callers fail closed.
func NewSecretCipherFromBase64(encoded string) (*SecretCipher, error) {
	trimmed := strings.TrimSpace(encoded)
	if trimmed == "" {
		return nil, ErrWebhookSigningUnconfigured
	}
	key, err := base64.StdEncoding.DecodeString(trimmed)
	if err != nil {
		return nil, ErrInvalidSigningKey
	}
	return NewSecretCipher(key)
}

// Encrypt seals plaintext using a fresh random GCM nonce prepended to the output.
func (c *SecretCipher) Encrypt(plaintext string) (string, error) {
	if c == nil || c.aead == nil {
		return "", ErrWebhookSigningUnconfigured
	}
	nonce := make([]byte, c.aead.NonceSize())
	if _, err := io.ReadFull(rand.Reader, nonce); err != nil {
		return "", err
	}
	sealed := c.aead.Seal(nonce, nonce, []byte(plaintext), nil)
	return base64.StdEncoding.EncodeToString(sealed), nil
}

// Decrypt opens a base64-encoded nonce||ciphertext produced by Encrypt.
func (c *SecretCipher) Decrypt(ciphertextB64 string) (string, error) {
	if c == nil || c.aead == nil {
		return "", ErrWebhookSigningUnconfigured
	}
	raw, err := base64.StdEncoding.DecodeString(ciphertextB64)
	if err != nil {
		return "", ErrSecretDecryptFailed
	}
	nonceSize := c.aead.NonceSize()
	if len(raw) <= nonceSize {
		return "", ErrSecretDecryptFailed
	}
	plain, err := c.aead.Open(nil, raw[:nonceSize], raw[nonceSize:], nil)
	if err != nil {
		return "", ErrSecretDecryptFailed
	}
	return string(plain), nil
}

// GenerateSigningSecret creates a new opaque webhook signing secret and its
// one-way SHA-256 digest.
func GenerateSigningSecret() (secret string, hash string, err error) {
	raw := make([]byte, SecretBytes)
	if _, err := rand.Read(raw); err != nil {
		return "", "", err
	}
	secret = "whsec_" + hex.EncodeToString(raw)
	return secret, HashSecret(secret), nil
}
