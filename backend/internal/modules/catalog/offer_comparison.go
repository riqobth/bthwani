package catalog

import (
	"encoding/json"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validPublicOfferComparison(raw []byte, store, item int64) bool {
	var fields map[string]json.RawMessage
	if json.Unmarshal(raw, &fields) != nil || len(fields) < 7 || len(fields) > 8 {
		return false
	}
	for _, key := range []string{"storeId", "itemId", "title", "unit", "priceMinor", "currency", "attributes"} {
		if len(fields[key]) == 0 || string(fields[key]) == "null" {
			return false
		}
	}
	if _, ok := fields["measurement"]; len(fields) == 8 && !ok {
		return false
	}
	if measurement, ok := fields["measurement"]; ok && (string(measurement) == "null" || string(measurement) == `""`) {
		return false
	}
	var value struct {
		StoreID     int64          `json:"storeId"`
		ItemID      int64          `json:"itemId"`
		Title       string         `json:"title"`
		Unit        string         `json:"unit"`
		Price       int64          `json:"priceMinor"`
		Currency    string         `json:"currency"`
		Measurement string         `json:"measurement"`
		Attributes  map[string]any `json:"attributes"`
	}
	if json.Unmarshal(raw, &value) != nil || value.StoreID != store || value.ItemID != item ||
		value.Title == "" || !httpapi.ValidTextField(value.Title, 120) || value.Unit == "" ||
		!httpapi.ValidTextField(value.Unit, 40) || value.Price < 0 || value.Price > 9007199254740991 ||
		!httpapi.ValidCurrencyCodeSyntax(value.Currency) || value.Attributes == nil ||
		(value.Measurement != "" && value.Measurement != "mass" && value.Measurement != "volume" && value.Measurement != "length") {
		return false
	}
	for key, attribute := range value.Attributes {
		if key == "" || !httpapi.ValidTextField(key, 120) {
			return false
		}
		switch attribute.(type) {
		case string, float64, bool:
		default:
			return false
		}
	}
	return true
}

func (a Catalog) GetPublicOfferComparison(w http.ResponseWriter, r *http.Request, store, item int64) {
	w.Header().Set("Cache-Control", "no-store")
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublicOfferComparison(r.Context(), queries.PublicOfferComparisonParams{TargetStore: store, Target: item})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	if !validPublicOfferComparison(raw, store, item) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}
