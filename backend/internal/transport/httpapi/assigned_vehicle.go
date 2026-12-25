package httpapi

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"strings"
	"unicode"
	"unicode/utf8"
)

// DecodeAssignedVehicle validates the task-scoped snapshot before returning it.
func DecodeAssignedVehicle(raw []byte) (*AssignedVehicle, error) {
	if len(raw) == 0 || string(raw) == "null" {
		return nil, nil
	}
	var vehicle AssignedVehicle
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&vehicle) != nil || decoder.Decode(&struct{}{}) != io.EOF || !vehicle.VehicleType.Valid() {
		return nil, errors.New("invalid assigned vehicle")
	}
	validText := func(value string, max int) bool {
		return value != "" && strings.TrimSpace(value) == value && utf8.RuneCountInString(value) <= max &&
			!strings.ContainsFunc(value, unicode.IsControl)
	}
	if !validText(vehicle.PlateNumber, 32) || !validText(vehicle.MakeModel, 80) || !validText(vehicle.Color, 40) {
		return nil, errors.New("invalid assigned vehicle")
	}
	return &vehicle, nil
}
