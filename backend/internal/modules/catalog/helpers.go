package catalog

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func purchaseStatus(w http.ResponseWriter, raw []byte, err error) bool {
	if err != nil {
		httpapi.WriteError(w, 503)
		return false
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return false
	case "404":
		httpapi.WriteError(w, 404)
		return false
	case "409":
		httpapi.WriteError(w, 409)
		return false
	}
	return true
}

func stockUUID(value any) (uuid.UUID, bool) {
	s, ok := value.(string)
	if !ok {
		return uuid.Nil, false
	}
	id, err := uuid.Parse(s)
	return id, err == nil && id != uuid.Nil && id.String() == s
}

func bundleComponents(body io.Reader) ([]int64, []int32, bool) {
	raw, err := io.ReadAll(io.LimitReader(body, 16385))
	if err != nil || len(raw) > 16384 {
		return nil, nil, false
	}
	d := json.NewDecoder(bytes.NewReader(raw))
	t, err := d.Token()
	if err != nil || t != json.Delim('{') {
		return nil, nil, false
	}
	t, err = d.Token()
	if err != nil || t != "components" {
		return nil, nil, false
	}
	t, err = d.Token()
	if err != nil || t != json.Delim('[') {
		return nil, nil, false
	}
	ids := []int64{}
	units := []int32{}
	seen := map[int64]bool{}
	for d.More() {
		if len(ids) >= 50 {
			return nil, nil, false
		}
		var part json.RawMessage
		if d.Decode(&part) != nil {
			return nil, nil, false
		}
		f, ok := httpapi.DecodeObjectFields(bytes.NewReader(part), 1024, "itemId", "quantity")
		if !ok {
			return nil, nil, false
		}
		id, iok := httpapi.ParseStrictInt64(f["itemId"], 1, 9007199254740991)
		qty, qok := httpapi.ParseStrictInt32(f["quantity"], 1, 10000)
		if !iok || !qok || seen[id] {
			return nil, nil, false
		}
		seen[id] = true
		ids = append(ids, id)
		units = append(units, qty)
	}
	t, err = d.Token()
	if err != nil || t != json.Delim(']') || len(ids) == 0 {
		return nil, nil, false
	}
	t, err = d.Token()
	if err != nil || t != json.Delim('}') {
		return nil, nil, false
	}
	if _, err = d.Token(); err != io.EOF {
		return nil, nil, false
	}
	return ids, units, true
}
