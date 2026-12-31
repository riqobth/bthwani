package bootstrap

import (
	"errors"
	"net"
	"net/url"
	"regexp"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/developer"
)

// This candidate is an explicitly synthetic, same-machine development server.
// It does not implement a deployable HTTPS or production database boundary.
type localConfig struct {
	db                  *pgxpool.Config
	diagnosticsDB       *pgxpool.Config
	identity            *url.URL
	paymentProvider     *url.URL
	paymentToken        string
	payoutToken         string
	developerWebhookKey *developer.SecretCipher
	listen              string
	browserOrigins      []string
}

var localSubdomainPattern = regexp.MustCompile(`^[a-z][a-z0-9-]{0,31}$`)

func validPort(port string, allowZero bool) bool {
	number, err := strconv.ParseUint(port, 10, 16)
	return err == nil && strconv.FormatUint(number, 10) == port && (allowZero || number != 0)
}

func localAddress(value string, allowZero bool) bool {
	host, port, err := net.SplitHostPort(value)
	if err != nil || host != "127.0.0.1" {
		return false
	}
	return validPort(port, allowZero)
}

func localOrigin(value string) (*url.URL, error) {
	u, err := url.Parse(value)
	if err != nil || u.Scheme != "http" || !localAddress(u.Host, false) || u.User != nil || u.Opaque != "" || u.Path != "" || u.RawPath != "" || u.RawQuery != "" || u.ForceQuery || u.Fragment != "" || u.RawFragment != "" || u.String() != value {
		return nil, errors.New("explicit loopback HTTP origin required")
	}
	return u, nil
}

func localBrowserOrigin(value string) (*url.URL, error) {
	if u, err := localOrigin(value); err == nil {
		return u, nil
	}
	u, err := url.Parse(value)
	if err != nil || u.Scheme != "http" || u.User != nil || u.Opaque != "" || u.Path != "" || u.RawPath != "" || u.RawQuery != "" || u.ForceQuery || u.Fragment != "" || u.RawFragment != "" || u.String() != value {
		return nil, errors.New("explicit loopback or .localhost HTTP origin required")
	}
	host, port, err := net.SplitHostPort(u.Host)
	if err != nil || !validPort(port, false) {
		return nil, errors.New("explicit loopback or .localhost HTTP origin required")
	}
	label, ok := strings.CutSuffix(host, ".localhost")
	if !ok || !localSubdomainPattern.MatchString(label) {
		return nil, errors.New("explicit loopback or .localhost HTTP origin required")
	}
	return u, nil
}

func loadLocalConfig(get func(string) string) (localConfig, error) {
	var c localConfig
	if get("BTHWANI_API_SYNTHETIC_LOCAL") != "1" {
		return c, errors.New("explicit synthetic local mode required")
	}
	if get("BTHWANI_FCM_PROJECT_ID") != "" {
		return c, errors.New("external FCM is forbidden in synthetic local mode")
	}
	var err error
	c.identity, err = localOrigin(get("BTHWANI_API_IDENTITY_URL"))
	if err != nil {
		return c, err
	}
	providerURL, providerToken := get("BTHWANI_SYNTHETIC_PAYMENT_PROVIDER_URL"), get("BTHWANI_SYNTHETIC_PAYMENT_PROVIDER_TOKEN")
	payoutToken := get("BTHWANI_SYNTHETIC_PAYMENT_PAYOUT_TOKEN")
	if payoutToken != "" && (providerURL == "" || providerToken == payoutToken || len(payoutToken) < 32) {
		return c, errors.New("distinct synthetic payout token required")
	}
	c.payoutToken = payoutToken
	if providerURL != "" || providerToken != "" {
		c.paymentProvider, err = localOrigin(providerURL)
		if err != nil || len(providerToken) < 32 {
			return c, errors.New("explicit synthetic payment provider origin and token required")
		}
		c.paymentToken = providerToken
	}
	if rawKey := get(developer.WebhookSigningKeyEnv); rawKey != "" {
		c.developerWebhookKey, err = developer.NewSecretCipherFromBase64(rawKey)
		if err != nil {
			return c, errors.New("invalid developer webhook signing key")
		}
	}
	c.listen = get("BTHWANI_API_LISTEN")
	if c.listen == "" {
		c.listen = "127.0.0.1:0"
	}
	if !localAddress(c.listen, true) {
		return c, errors.New("loopback listener required")
	}
	values := get("BTHWANI_API_BROWSER_ORIGINS")
	if values == "" { // Keep the original single-origin setting for local callers.
		values = get("BTHWANI_API_BROWSER_ORIGIN")
	}
	seen := map[string]bool{}
	if values != "" {
		for _, value := range strings.Split(values, ",") {
			if _, err = localBrowserOrigin(value); err != nil || seen[value] {
				return c, errors.New("invalid or duplicate browser origin")
			}
			seen[value] = true
			c.browserOrigins = append(c.browserOrigins, value)
		}
	}
	dsn := get("BTHWANI_API_RUNTIME_DSN")
	if dsn == "" {
		return c, errors.New("explicit synthetic database configuration required")
	}
	c.db, err = pgxpool.ParseConfig(dsn)
	if err != nil {
		return c, errors.New("invalid synthetic database configuration")
	}
	db := c.db.ConnConfig
	if db.Host != "127.0.0.1" || db.Port == 0 || db.Port == 5432 || db.Database != "stores" || db.User != "scope_runtime" || len(db.Fallbacks) != 0 {
		return c, errors.New("isolated loopback Store fixture required")
	}
	if raw := get("BTHWANI_API_DIAGNOSTICS_DSN"); raw != "" {
		diagnostics, err := pgxpool.ParseConfig(raw)
		if err == nil {
			conn := diagnostics.ConnConfig
			if conn.Host == db.Host && conn.Port == db.Port && conn.Database == db.Database &&
				conn.User == "platform_diagnostics" && len(conn.Fallbacks) == 0 {
				diagnostics.MinConns = 0
				diagnostics.MinIdleConns = 0
				diagnostics.MaxConns = 1
				if conn.RuntimeParams == nil {
					conn.RuntimeParams = map[string]string{}
				}
				conn.RuntimeParams["default_transaction_read_only"] = "on"
				c.diagnosticsDB = diagnostics
			}
		}
	}
	return c, nil
}
