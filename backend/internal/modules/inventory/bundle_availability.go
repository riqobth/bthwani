package inventory

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"unicode/utf8"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// Decode the location and every component without accepting duplicate fields.
func bundlePreviewInput(body io.Reader) ([]int64, []int32, pgtype.UUID, bool) {
	var branch pgtype.UUID
	raw, err := io.ReadAll(io.LimitReader(body, 16385))
	if err != nil || len(raw) > 16384 || !utf8.Valid(raw) {
		return nil, nil, branch, false
	}
	d := json.NewDecoder(bytes.NewReader(raw))
	token, err := d.Token()
	if err != nil || token != json.Delim('{') {
		return nil, nil, branch, false
	}
	seenFields := map[string]bool{}
	var components json.RawMessage
	for d.More() {
		token, err = d.Token()
		key, ok := token.(string)
		if err != nil || !ok || seenFields[key] {
			return nil, nil, branch, false
		}
		seenFields[key] = true
		switch key {
		case "components":
			if d.Decode(&components) != nil {
				return nil, nil, branch, false
			}
		case "branchId":
			var value any
			if d.Decode(&value) != nil {
				return nil, nil, branch, false
			}
			id, valid := httpapi.ParseCanonicalUUID(value)
			if !valid {
				return nil, nil, branch, false
			}
			branch = bundleUUID(id)
		default:
			return nil, nil, branch, false
		}
	}
	token, err = d.Token()
	if err != nil || token != json.Delim('}') || !seenFields["components"] {
		return nil, nil, branch, false
	}
	if _, err = d.Token(); err != io.EOF {
		return nil, nil, branch, false
	}
	ids, units, ok := bundleComponents(bytes.NewReader(append(append([]byte(`{"components":`), components...), '}')))
	return ids, units, branch, ok
}

// Decode each component separately to reject duplicate fields at every level.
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

func (a Inventory) PreviewStoreBundleAvailability(w http.ResponseWriter, r *http.Request, store int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	ids, units, branch, ok := bundlePreviewInput(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OwnerBundleAvailability(r.Context(), queries.OwnerBundleAvailabilityParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, Items: ids, Units: units, Branch: branch,
	})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var result struct {
		MaxBundles *int64 `json:"maxBundles"`
	}
	if json.Unmarshal(raw, &result) != nil || result.MaxBundles == nil || *result.MaxBundles < 0 || *result.MaxBundles > 2147483647 {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}
