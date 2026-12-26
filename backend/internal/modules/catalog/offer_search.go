package catalog

import "strings"

// A barcode lookup is exact. Preserve leading zeroes and reject other text.
func publicGTINQuery(query string) (string, bool) {
	code := strings.Map(func(r rune) rune {
		switch {
		case r >= '٠' && r <= '٩':
			return '0' + r - '٠'
		case r >= '۰' && r <= '۹':
			return '0' + r - '۰'
		default:
			return r
		}
	}, strings.TrimSpace(query))
	return code, validGTIN(code)
}
