package shopping

import (
	"encoding/json"
	"math"
	"net/http"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func destinationText(value any, max int) (string, bool) {
	s, ok := value.(string)
	if !ok || s == "" || strings.TrimSpace(s) != s || utf8.RuneCountInString(s) > max || strings.IndexFunc(s, unicode.IsControl) >= 0 {
		return "", false
	}
	return s, true
}

func parseDestination(value any) (DestinationInput, bool) {
	fields, ok := value.(map[string]any)
	if !ok {
		return DestinationInput{}, false
	}
	kind, ok := fields["kind"].(string)
	if !ok {
		return DestinationInput{}, false
	}
	d := DestinationInput{Kind: kind}
	switch kind {
	case "saved":
		if len(fields) != 3 {
			return d, false
		}
		d.AddressID, ok = httpapi.ParseStrictInt64(fields["addressId"], 1, maxSafeRevision)
		if !ok {
			return d, false
		}
		d.AddressRevision, ok = fields["addressRevision"].(string)
		if !ok || len(d.AddressRevision) > 19 || d.AddressRevision == "" || d.AddressRevision[0] == '0' {
			return d, false
		}
		n, err := strconv.ParseInt(d.AddressRevision, 10, 64)
		return d, err == nil && n > 0 && strconv.FormatInt(n, 10) == d.AddressRevision
	case "manual":
		if len(fields) != 4 && len(fields) != 6 {
			return d, false
		}
		d.ServiceAreaID, ok = httpapi.ParseStrictInt64(fields["serviceAreaId"], 1, maxSafeRevision)
		if !ok {
			return d, false
		}
		d.Address, ok = destinationText(fields["address"], 240)
		if !ok {
			return d, false
		}
		d.RecipientName, ok = destinationText(fields["recipientName"], 100)
		if !ok {
			return d, false
		}
		lat, hasLat := fields["latitude"]
		lon, hasLon := fields["longitude"]
		if hasLat != hasLon || len(fields) != 4+boolCount(hasLat)*2 {
			return d, false
		}
		if hasLat {
			latN, a := lat.(json.Number)
			lonN, b := lon.(json.Number)
			if !a || !b {
				return d, false
			}
			x, e1 := latN.Float64()
			y, e2 := lonN.Float64()
			if e1 != nil || e2 != nil || math.IsNaN(x) || math.IsNaN(y) || x < -90 || x > 90 || y < -180 || y > 180 {
				return d, false
			}
			d.Latitude = &x
			d.Longitude = &y
		}
		return d, true
	default:
		return d, false
	}
}

func boolCount(b bool) int {
	if b {
		return 1
	}
	return 0
}

type createRequestInput struct {
	RequestID               uuid.UUID
	ProductURL, OptionsText string
	Quantity                int64
	SiteID                  int64
	Destination             DestinationInput
}

func decodeCreateRequest(r *http.Request) (createRequestInput, bool) {
	var out createRequestInput
	f, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 8192,
		[]string{"requestId", "productUrl", "quantity", "destination"}, []string{"optionsText", "siteId"})
	if !ok {
		return out, false
	}
	raw, ok := f["requestId"].(string)
	if !ok {
		return out, false
	}
	key, err := uuid.Parse(raw)
	if err != nil || key == uuid.Nil || key.String() != raw {
		return out, false
	}
	out.RequestID = key
	if v, exists := f["siteId"]; exists {
		out.SiteID, ok = httpapi.ParseStrictInt64(v, 1, maxSafeRevision)
		if !ok {
			return out, false
		}
	}
	out.ProductURL, ok = f["productUrl"].(string)
	if !ok {
		return out, false
	}
	if v, exists := f["optionsText"]; exists {
		out.OptionsText, ok = v.(string)
		if !ok {
			return out, false
		}
	}
	out.Quantity, ok = httpapi.ParseStrictInt64(f["quantity"], 1, maxSafeRevision)
	if !ok {
		return out, false
	}
	out.Destination, ok = parseDestination(f["destination"])
	if !ok {
		return out, false
	}
	_, err = validateCreation(out.ProductURL, out.OptionsText, out.Quantity)
	return out, err == nil
}

func (h *Handler) HandleAttachDestination(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := h.requireCustomer(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if h.writer == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	if !httpapi.ValidSafeID(id) {
		http.Error(w, "invalid request", http.StatusBadRequest)
		return
	}
	f, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 4096, []string{"revision", "destination"}, nil)
	revision, revOK := httpapi.ParseStrictInt64(f["revision"], 1, maxSafeRevision-1)
	dest, destOK := parseDestination(f["destination"])
	if !ok || !revOK || !destOK {
		http.Error(w, "invalid destination", http.StatusBadRequest)
		return
	}
	next, err := h.writer.AttachDestination(r.Context(), subject, id, revision, dest)
	if err != nil {
		writeFailure(w, err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(RequestResult{ID: id, State: StateDraft, Revision: next})
}
