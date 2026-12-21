package httpapi

import (
	"net/http"
	"strconv"
)

// ValidHistoryQuery rejects ambiguous cursors and noncanonical identifiers.
func ValidHistoryQuery(r *http.Request, before, id *int64) bool {
	if before != nil && id != nil {
		return false
	}
	for key, values := range r.URL.Query() {
		if (key != "before" && key != "id") || len(values) != 1 {
			return false
		}
		n, err := strconv.ParseInt(values[0], 10, 64)
		if err != nil || !ValidSafeID(n) || strconv.FormatInt(n, 10) != values[0] {
			return false
		}
	}
	return true
}
