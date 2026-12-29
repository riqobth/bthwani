package developer

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"time"
)

var (
	ErrUnauthorized      = errors.New("developer: unauthorized api credential")
	ErrInsufficientScope = errors.New("developer: insufficient api credential scope")
)

// APICredentialRecord holds the stored fields required to verify a presented
// API credential. It is never serialized to HTTP responses.
type APICredentialRecord struct {
	ID         int64
	OwnerScope string
	KeyPrefix  string
	SecretHash string
	Scopes     []string
	State      string
	ExpiresAt  *time.Time
	Revision   int64
}

// CredentialLookup retrieves an API credential record by its non-secret prefix.
type CredentialLookup interface {
	LookupAPICredential(ctx context.Context, keyPrefix string) (APICredentialRecord, error)
}

// VerifiedCredential describes an authenticated, active, non-expired API
// credential authorized for the requested scope.
type VerifiedCredential struct {
	ID         int64
	OwnerScope string
	KeyPrefix  string
	Scopes     []string
}

// ParseCredentialPrefix extracts the btw_<8 hex> lookup prefix from a token.
func ParseCredentialPrefix(token string) (string, bool) {
	token = strings.TrimSpace(token)
	if !strings.HasPrefix(token, "btw_") {
		return "", false
	}
	rest := token[4:]
	sep := strings.IndexByte(rest, '_')
	if sep != 8 {
		return "", false
	}
	hexPart := rest[:8]
	for i := 0; i < len(hexPart); i++ {
		c := hexPart[i]
		isHex := (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')
		if !isHex {
			return "", false
		}
	}
	if len(rest) <= 9 {
		return "", false
	}
	return "btw_" + hexPart, true
}

// VerifyAPICredential validates candidateToken against stored hash, active state,
// expiry, and requiredScope.
func VerifyAPICredential(
	ctx context.Context,
	lookup CredentialLookup,
	candidateToken string,
	requiredScope string,
	now time.Time,
) (VerifiedCredential, error) {
	prefix, ok := ParseCredentialPrefix(candidateToken)
	if !ok || lookup == nil {
		return VerifiedCredential{}, ErrUnauthorized
	}
	rec, err := lookup.LookupAPICredential(ctx, prefix)
	if err != nil {
		return VerifiedCredential{}, ErrUnauthorized
	}
	if !VerifySecret(candidateToken, rec.SecretHash) {
		return VerifiedCredential{}, ErrUnauthorized
	}
	if rec.State != "active" {
		return VerifiedCredential{}, ErrUnauthorized
	}
	if rec.ExpiresAt != nil && !now.UTC().Before(rec.ExpiresAt.UTC()) {
		return VerifiedCredential{}, ErrUnauthorized
	}
	if !HasScope(rec.Scopes, requiredScope) {
		return VerifiedCredential{}, ErrInsufficientScope
	}
	return VerifiedCredential{
		ID:         rec.ID,
		OwnerScope: rec.OwnerScope,
		KeyPrefix:  rec.KeyPrefix,
		Scopes:     append([]string(nil), rec.Scopes...),
	}, nil
}

func bearerTokenFromRequest(r *http.Request) string {
	auth := strings.TrimSpace(r.Header.Get("Authorization"))
	if len(auth) < 8 || !strings.EqualFold(auth[:7], "Bearer ") {
		return ""
	}
	return strings.TrimSpace(auth[7:])
}
