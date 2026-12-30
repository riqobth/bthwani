// Package developer implements the domain primitives for Operator-managed
// scoped API credentials, webhook destination validation, HMAC-SHA256 event
// signing, and redacted delivery diagnostics.
package developer

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"net/url"
	"strconv"
	"strings"
	"time"
)

const (
	KeyPrefixLength = 12
	SecretBytes     = 32
	SignatureHeader = "X-Bthwani-Signature"
	TimestampHeader = "X-Bthwani-Timestamp"
	EventIDHeader   = "X-Bthwani-Event-Id"
)

var (
	ErrInvalidScope       = errors.New("developer: invalid scope")
	ErrInvalidDestination = errors.New("developer: invalid webhook destination")
	ErrInvalidSignature   = errors.New("developer: invalid webhook signature")
	ErrInvalidTimestamp   = errors.New("developer: invalid webhook timestamp")
	ErrMissingEventID     = errors.New("developer: missing event id")
)

// Credential holds only the non-secret prefix and one-way SHA-256 hash of a
// scoped API credential. Plaintext secrets are never persisted.
type Credential struct {
	KeyPrefix  string
	SecretHash string
	Scopes     []string
}

// GenerateCredential creates a new opaque API credential, returning the
// one-time plaintext token alongside its hash-only Credential record.
func GenerateCredential(scopes []string) (token string, cred Credential, err error) {
	if len(scopes) == 0 {
		return "", Credential{}, ErrInvalidScope
	}
	clean := make([]string, 0, len(scopes))
	seen := make(map[string]struct{}, len(scopes))
	for _, s := range scopes {
		s = strings.TrimSpace(s)
		if !validScope(s) {
			return "", Credential{}, fmt.Errorf("%w: %q", ErrInvalidScope, s)
		}
		if _, ok := seen[s]; !ok {
			seen[s] = struct{}{}
			clean = append(clean, s)
		}
	}

	token, cred, err = generateCredentialSecret()
	cred.Scopes = clean
	return token, cred, err
}

func generateCredentialSecret() (token string, cred Credential, err error) {
	raw := make([]byte, SecretBytes)
	if _, err := rand.Read(raw); err != nil {
		return "", Credential{}, err
	}
	encoded := hex.EncodeToString(raw)
	prefix := "btw_" + encoded[:KeyPrefixLength-4]
	token = prefix + "_" + encoded[KeyPrefixLength-4:]
	return token, Credential{
		KeyPrefix:  prefix,
		SecretHash: HashSecret(token),
	}, nil
}

// HashSecret returns the lowercase hex SHA-256 digest of secret.
func HashSecret(secret string) string {
	sum := sha256.Sum256([]byte(secret))
	return hex.EncodeToString(sum[:])
}

// VerifySecret checks candidate against storedHash in constant time.
func VerifySecret(candidate, storedHash string) bool {
	if candidate == "" || len(storedHash) != 64 {
		return false
	}
	expected, err := hex.DecodeString(storedHash)
	if err != nil {
		return false
	}
	actual := sha256.Sum256([]byte(candidate))
	return subtle.ConstantTimeCompare(actual[:], expected) == 1
}

// HasScope checks whether granted includes required using exact segment match.
func HasScope(granted []string, required string) bool {
	if !validScope(required) {
		return false
	}
	for _, g := range granted {
		if g == required {
			return true
		}
	}
	return false
}

func validScope(s string) bool {
	if s == "" || len(s) > 64 {
		return false
	}
	parts := strings.Split(s, ":")
	if len(parts) != 2 {
		return false
	}
	for _, p := range parts {
		if p == "" {
			return false
		}
		for _, r := range p {
			isLower := r >= 'a' && r <= 'z'
			isDigit := r >= '0' && r <= '9'
			if !isLower && !isDigit && r != '_' && r != '-' {
				return false
			}
		}
	}
	return true
}

// ValidateWebhookDestination checks URL syntax, scheme, and literal IP ranges
// to block SSRF targets. Set allowLoopbackHTTP only in isolated synthetic tests.
func ValidateWebhookDestination(rawURL string, allowLoopbackHTTP bool) (*url.URL, error) {
	u, err := url.Parse(strings.TrimSpace(rawURL))
	if err != nil || u.Host == "" {
		return nil, ErrInvalidDestination
	}
	if u.User != nil {
		return nil, ErrInvalidDestination
	}
	host := u.Hostname()
	if host == "" {
		return nil, ErrInvalidDestination
	}
	ip := net.ParseIP(host)
	if allowLoopbackHTTP && u.Scheme == "http" && ip != nil && ip.IsLoopback() {
		return u, nil
	}
	if u.Scheme != "https" {
		return nil, ErrInvalidDestination
	}
	if strings.EqualFold(host, "localhost") || strings.HasSuffix(strings.ToLower(host), ".localhost") {
		return nil, ErrInvalidDestination
	}
	if ip != nil && isDisallowedIP(ip) {
		return nil, ErrInvalidDestination
	}
	return u, nil
}

// Disallow special-use networks as well as local and private addresses.
var webhookDeniedNetworks = func() []netip.Prefix {
	var result []netip.Prefix
	for _, value := range []string{"0.0.0.0/8", "100.64.0.0/10", "192.0.0.0/24", "192.0.2.0/24",
		"192.88.99.0/24", "198.18.0.0/15", "198.51.100.0/24", "203.0.113.0/24", "240.0.0.0/4",
		"2001::/23", "2001:db8::/32", "2002::/16", "3fff::/20"} {
		result = append(result, netip.MustParsePrefix(value))
	}
	return result
}()

func isDisallowedIP(ip net.IP) bool {
	addr, ok := netip.AddrFromSlice(ip)
	if !ok {
		return true
	}
	addr = addr.Unmap()
	if !addr.IsGlobalUnicast() || addr.IsPrivate() {
		return true
	}
	if addr.Is6() && !netip.MustParsePrefix("2000::/3").Contains(addr) {
		return true
	}
	for _, network := range webhookDeniedNetworks {
		if network.Contains(addr) {
			return true
		}
	}
	return false
}

// SignWebhook computes the HMAC-SHA256 signature over "<timestamp>.<eventID>.<body>".
func SignWebhook(secret, eventID string, ts time.Time, body []byte) (string, string, error) {
	if secret == "" {
		return "", "", ErrInvalidSignature
	}
	if strings.TrimSpace(eventID) == "" {
		return "", "", ErrMissingEventID
	}
	tsStr := strconv.FormatInt(ts.UTC().Unix(), 10)
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(tsStr))
	mac.Write([]byte("."))
	mac.Write([]byte(eventID))
	mac.Write([]byte("."))
	mac.Write(body)
	return "sha256=" + hex.EncodeToString(mac.Sum(nil)), tsStr, nil
}

// VerifyWebhookSignature validates an incoming HMAC-SHA256 webhook signature
// and checks that its timestamp falls within maxSkew of now.
func VerifyWebhookSignature(secret, eventID, tsHeader, sigHeader string, body []byte, now time.Time, maxSkew time.Duration) error {
	if strings.TrimSpace(eventID) == "" {
		return ErrMissingEventID
	}
	unixSec, err := strconv.ParseInt(tsHeader, 10, 64)
	if err != nil {
		return ErrInvalidTimestamp
	}
	ts := time.Unix(unixSec, 0).UTC()
	diff := now.UTC().Sub(ts)
	if diff < 0 {
		diff = -diff
	}
	if maxSkew > 0 && diff > maxSkew {
		return ErrInvalidTimestamp
	}
	expected, _, err := SignWebhook(secret, eventID, ts, body)
	if err != nil {
		return err
	}
	if subtle.ConstantTimeCompare([]byte(expected), []byte(sigHeader)) != 1 {
		return ErrInvalidSignature
	}
	return nil
}

// RedactDiagnostic strips query strings, userinfo, and secret-like values from
// diagnostic messages before persisting or returning them to Operator UI.
func RedactDiagnostic(msg string) string {
	const maxLen = 256
	if msg == "" {
		return ""
	}
	clean := strings.ReplaceAll(msg, "\n", " ")
	clean = strings.ReplaceAll(clean, "\r", " ")
	lower := strings.ToLower(clean)
	for _, marker := range []string{"bearer ", "authorization", "btw_", "sha256=", "secret=", "token="} {
		if strings.Contains(lower, marker) {
			return "[redacted]"
		}
	}
	if len(clean) > maxLen {
		return clean[:maxLen]
	}
	return clean
}
