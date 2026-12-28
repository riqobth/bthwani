package geography

import (
	"encoding/json"
	"strconv"
	"strings"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func parseSafeIDField(v any) (int64, bool) {
	n, ok := v.(json.Number)
	if !ok {
		return 0, false
	}
	id, err := strconv.ParseInt(n.String(), 10, 64)
	if err != nil || strconv.FormatInt(id, 10) != n.String() || !httpapi.ValidSafeID(id) {
		return 0, false
	}
	return id, true
}

func parseRevision(value any) (int64, bool) {
	raw, ok := value.(string)
	if !ok || raw == "" {
		return 0, false
	}
	revision, err := strconv.ParseInt(raw, 10, 64)
	return revision, err == nil && revision > 0 && strconv.FormatInt(revision, 10) == raw
}

func validCountryCode(value string) bool {
	return len(value) == 2 && value == strings.ToUpper(value) && value[0] >= 'A' && value[0] <= 'Z' && value[1] >= 'A' && value[1] <= 'Z'
}
