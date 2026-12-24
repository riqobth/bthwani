package services

import (
	"encoding/json"
	"errors"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const serviceProjectionHeader = "X-BTHWANI-Service-Projection"

type serviceProjection uint8

const (
	noServiceProjection serviceProjection = iota
	singleServiceProjection
	pageServiceProjection
)

// A missing header retains the original contract for installed clients. Reject
// unsupported or ambiguous versions before performing any mutation.
func negotiateServiceProjection(w http.ResponseWriter, r *http.Request) (legacy bool, ok bool) {
	w.Header().Add("Vary", serviceProjectionHeader)
	versions := r.Header.Values(serviceProjectionHeader)
	if len(versions) == 0 {
		return true, true
	}
	if len(versions) == 1 && versions[0] == "2" {
		return false, true
	}
	httpapi.WriteError(w, http.StatusBadRequest)
	return false, false
}

// Keep the legacy response an explicit allowlist. Newly added fields and
// private metadata must never enter the old contract by default.
var legacyServiceRequestFields = [...]string{
	"id", "customerPersonId", "revision", "status", "description",
	"pickupAddress", "pickupLatitude", "pickupLongitude", "dropoffAddress",
	"dropoffLatitude", "dropoffLongitude", "policy", "documents", "quote",
	"acceptedQuoteRevision", "acceptedAt", "createdAt", "updatedAt",
}

var errInvalidServiceProjection = errors.New("invalid service request projection")

func legacyServiceRequest(raw json.RawMessage) (json.RawMessage, error) {
	var source map[string]json.RawMessage
	if err := json.Unmarshal(raw, &source); err != nil || source == nil {
		return nil, errInvalidServiceProjection
	}
	result := make(map[string]json.RawMessage, len(legacyServiceRequestFields))
	for _, field := range legacyServiceRequestFields {
		value, found := source[field]
		if !found {
			return nil, errInvalidServiceProjection
		}
		result[field] = value
	}
	var status string
	if err := json.Unmarshal(source["status"], &status); err != nil {
		return nil, errInvalidServiceProjection
	}
	switch status {
	case "in_progress", "completed":
		result["status"] = json.RawMessage(`"accepted"`)
	case "requested", "quoted", "accepted", "cancelled":
	default:
		return nil, errInvalidServiceProjection
	}
	return json.Marshal(result)
}

func legacyServiceProjection(raw []byte, projection serviceProjection) ([]byte, error) {
	switch projection {
	case singleServiceProjection:
		return legacyServiceRequest(raw)
	case pageServiceProjection:
		var source map[string]json.RawMessage
		if err := json.Unmarshal(raw, &source); err != nil || source == nil {
			return nil, errInvalidServiceProjection
		}
		var items []json.RawMessage
		var more bool
		if err := json.Unmarshal(source["items"], &items); err != nil || items == nil {
			return nil, errInvalidServiceProjection
		}
		if err := json.Unmarshal(source["more"], &more); err != nil || string(source["more"]) == "null" {
			return nil, errInvalidServiceProjection
		}
		for i, item := range items {
			var err error
			items[i], err = legacyServiceRequest(item)
			if err != nil {
				return nil, err
			}
		}
		return json.Marshal(struct {
			Items []json.RawMessage `json:"items"`
			More  bool              `json:"more"`
		}{Items: items, More: more})
	default:
		return nil, errInvalidServiceProjection
	}
}
