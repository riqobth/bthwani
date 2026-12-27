package logistics

import (
	"bytes"
	"encoding/json"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeParcelBody(w http.ResponseWriter, r *http.Request, dst any) bool {
	if !httpapi.DecodeJSONBody(r, 8<<10, dst) {
		httpapi.WriteError(w, 400)
		return false
	}
	return true
}

func decodeParcelBodyWithRequiredPins(w http.ResponseWriter, r *http.Request, dst any) bool {
	data, ok := httpapi.ReadJSONObject(r, 8<<10)
	if !ok {
		httpapi.WriteError(w, 400)
		return false
	}
	var fields map[string]json.RawMessage
	if json.Unmarshal(data, &fields) != nil {
		httpapi.WriteError(w, 400)
		return false
	}
	for _, field := range []string{"pickupLatitude", "pickupLongitude", "dropoffLatitude", "dropoffLongitude"} {
		value, present := fields[field]
		if !present || bytes.Equal(bytes.TrimSpace(value), []byte("null")) {
			httpapi.WriteError(w, 400)
			return false
		}
	}
	return decodeParcelJSON(w, data, dst)
}

func decodeParcelJSON(w http.ResponseWriter, data []byte, dst any) bool {
	dec := json.NewDecoder(bytes.NewReader(data))
	dec.DisallowUnknownFields()
	if dec.Decode(dst) != nil {
		httpapi.WriteError(w, 400)
		return false
	}
	return true
}
