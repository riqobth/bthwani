package geography

import (
	"encoding/json"
	"io"
	"math"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeAddressPin(fields map[string]any) (lat, lon *float64, provided, valid bool) {
	a, hasLat := fields["latitude"]
	b, hasLon := fields["longitude"]
	if !hasLat && !hasLon {
		return nil, nil, false, true
	}
	if !hasLat || !hasLon {
		return nil, nil, true, false
	}
	if a == nil && b == nil {
		return nil, nil, true, true
	}
	parse := func(v any, limit float64) (float64, bool) {
		n, ok := v.(json.Number)
		if !ok {
			return 0, false
		}
		f, err := n.Float64()
		return f, err == nil && !math.IsNaN(f) && !math.IsInf(f, 0) && f >= -limit && f <= limit
	}
	x, okX := parse(a, 90)
	y, okY := parse(b, 180)
	if !okX || !okY {
		return nil, nil, true, false
	}
	return &x, &y, true, true
}

func decodeCreateCustomerAddress(body io.Reader) (httpapi.CreateCustomerAddressInput, bool) {
	var out httpapi.CreateCustomerAddressInput
	fields, ok := httpapi.DecodeObjectFieldsWithOptionalNullable(body, 4096,
		[]string{"label", "serviceAreaId", "address", "recipientName", "isDefault"},
		[]string{"latitude", "longitude"}, []string{"latitude", "longitude"})
	if !ok {
		return out, false
	}
	label, okL := fields["label"].(string)
	areaID, okA := parseSafeIDField(fields["serviceAreaId"])
	address, okAddr := fields["address"].(string)
	recipient, okR := fields["recipientName"].(string)
	isDefault, okD := fields["isDefault"].(bool)
	lat, lon, _, pinOK := decodeAddressPin(fields)
	if !okL || !okA || !okAddr || !okR || !okD || !pinOK ||
		label == "" || !httpapi.ValidTextField(label, 60) ||
		address == "" || !httpapi.ValidTextField(address, 240) ||
		recipient == "" || !httpapi.ValidTextField(recipient, 100) {
		return out, false
	}
	return httpapi.CreateCustomerAddressInput{
		Label:         label,
		ServiceAreaId: areaID,
		Address:       address,
		RecipientName: recipient,
		IsDefault:     isDefault,
		Latitude:      lat, Longitude: lon,
	}, true
}

func decodeUpdateCustomerAddress(body io.Reader) (httpapi.UpdateCustomerAddressInput, int64, bool, bool) {
	var out httpapi.UpdateCustomerAddressInput
	fields, ok := httpapi.DecodeObjectFieldsWithOptionalNullable(body, 4096,
		[]string{"label", "serviceAreaId", "address", "recipientName", "isDefault", "revision"},
		[]string{"latitude", "longitude"}, []string{"latitude", "longitude"})
	if !ok {
		return out, 0, false, false
	}
	label, okL := fields["label"].(string)
	areaID, okA := parseSafeIDField(fields["serviceAreaId"])
	address, okAddr := fields["address"].(string)
	recipient, okR := fields["recipientName"].(string)
	isDefault, okD := fields["isDefault"].(bool)
	rev, okRev := parseRevision(fields["revision"])
	lat, lon, provided, pinOK := decodeAddressPin(fields)
	if !okL || !okA || !okAddr || !okR || !okD || !okRev || !pinOK ||
		label == "" || !httpapi.ValidTextField(label, 60) ||
		address == "" || !httpapi.ValidTextField(address, 240) ||
		recipient == "" || !httpapi.ValidTextField(recipient, 100) {
		return out, 0, false, false
	}
	return httpapi.UpdateCustomerAddressInput{
		Label:         label,
		ServiceAreaId: areaID,
		Address:       address,
		RecipientName: recipient,
		IsDefault:     isDefault,
		Revision:      strconv.FormatInt(rev, 10),
		Latitude:      lat, Longitude: lon,
	}, rev, provided, true
}

func pinCoordinate(v *float64) pgtype.Float8 {
	if v == nil {
		return pgtype.Float8{}
	}
	return pgtype.Float8{Float64: *v, Valid: true}
}
