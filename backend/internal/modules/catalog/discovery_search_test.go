package catalog

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestDiscoveryOffersPreservePublicContractForMixedResults(t *testing.T) {
	response := httptest.NewRecorder()
	writeDiscoveryOffers(response, []byte(`[
		{"id":1,"storeId":7,"title":"Bread","unit":"loaf","priceMinor":50,"currency":"YER",
		"stockQty":4,"centralStockQty":4,"pickupStock":[],
		"category":{"id":2,"nameAr":"خبز","nameEn":"Bread","aliases":[],"sortOrder":0,"icon":"grid"}},
		{"itemId":3,"storeId":7,"title":"Rice","kind":"mass","baseUnit":"غ","basisBase":1000,
		"rateMinor":850,"currency":"YER","revision":"1","availableBase":5000,"centralAvailableBase":5000,"pickupStock":[]}
	]`), nil)
	if response.Code != http.StatusOK {
		t.Fatalf("status = %d, body = %s", response.Code, response.Body)
	}
	var rows []map[string]json.RawMessage
	if err := json.Unmarshal(response.Body.Bytes(), &rows); err != nil || len(rows) != 2 {
		t.Fatalf("expected two offers: %v, %s", err, response.Body)
	}
	var category map[string]json.RawMessage
	if err := json.Unmarshal(rows[0]["category"], &category); err != nil || string(category["parentId"]) != "null" {
		t.Fatalf("root category must include a null parentId: %v, %s", err, rows[0]["category"])
	}
	if string(rows[1]["itemId"]) != "3" || string(rows[1]["rateMinor"]) != "850" ||
		string(rows[1]["basisBase"]) != "1000" || rows[1]["stockQty"] != nil {
		t.Fatalf("variable offer must preserve its own quantity and price basis: %s", response.Body)
	}
}
