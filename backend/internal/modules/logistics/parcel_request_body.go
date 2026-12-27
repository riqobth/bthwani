package logistics

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeParcelBody(w http.ResponseWriter, r *http.Request, dst any) bool {
	data, ok := readParcelBody(w, r)
	if !ok {
		return false
	}
	return decodeParcelJSON(w, data, dst)
}

func decodeParcelBodyWithRequiredPins(w http.ResponseWriter, r *http.Request, dst any) bool {
	data, ok := readParcelBody(w, r)
	if !ok {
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

func readParcelBody(w http.ResponseWriter, r *http.Request) ([]byte, bool) {
	if r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return nil, false
	}
	data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, 8<<10))
	if err != nil {
		httpapi.WriteError(w, 400)
		return nil, false
	}
	return data, true
}

func decodeParcelJSON(w http.ResponseWriter, data []byte, dst any) bool {
	dec := json.NewDecoder(bytes.NewReader(data))
	dec.DisallowUnknownFields()
	if dec.Decode(dst) != nil {
		httpapi.WriteError(w, 400)
		return false
	}
	var trailing any
	if err := dec.Decode(&trailing); !errors.Is(err, io.EOF) {
		httpapi.WriteError(w, 400)
		return false
	}
	return true
}
