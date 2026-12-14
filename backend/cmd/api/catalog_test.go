package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDecodeCreateCatalogItem(t *testing.T) {
	valid := `{"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed","title":"خبز بر","unit":"رغيف","priceMinor":250,"currency":"YER","stockQty":15,"available":true}`
	got, ok := decodeCreateCatalogItem(strings.NewReader(valid))
	if !ok || got.Title != "خبز بر" || got.PriceMinor != 250 || got.StockQty != 15 || !got.Available || got.Currency != "YER" {
		t.Fatalf("valid create catalog item rejected: (%+v, %v)", got, ok)
	}

	invalid := []string{
		`{}`,
		valid + `{}`,
		strings.Replace(valid, `"available":true`, `"available":true,"extra":1`, 1),
		strings.Replace(valid, `"title":"خبز بر"`, `"title":"خبز بر","title":"مكرر"`, 1),
		strings.Replace(valid, `"priceMinor":250`, `"priceMinor":250.5`, 1),
		strings.Replace(valid, `"priceMinor":250`, `"priceMinor":250.0`, 1),
		strings.Replace(valid, `"priceMinor":250`, `"priceMinor":0`, 1),
		strings.Replace(valid, `"priceMinor":250`, `"priceMinor":9007199254740992`, 1),
		strings.Replace(valid, `"stockQty":15`, `"stockQty":-1`, 1),
		strings.Replace(valid, `"stockQty":15`, `"stockQty":1.5`, 1),
		strings.Replace(valid, `"stockQty":15`, `"stockQty":"15"`, 1),
		strings.Replace(valid, `"currency":"YER"`, `"currency":"yer"`, 1),
		strings.Replace(valid, `"currency":"YER"`, `"currency":"YE"`, 1),
		strings.Replace(valid, `"title":"خبز بر"`, `"title":""`, 1),
		strings.Replace(valid, `"title":"خبز بر"`, `"title":" خبز"`, 1),
		strings.Replace(valid, `"title":"خبز بر"`, `"title":"bad\u0000item"`, 1),
		strings.Replace(valid, `"title":"خبز بر"`, `"title":"bad\ufffditem"`, 1),
		strings.Replace(valid, `"unit":"رغيف"`, `"unit":""`, 1),
		strings.Replace(valid, `"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed"`, `"requestId":"bad"`, 1),
		strings.Replace(valid, `"available":true`, `"available":"true"`, 1),
	}
	for _, raw := range invalid {
		if _, ok := decodeCreateCatalogItem(strings.NewReader(raw)); ok {
			t.Errorf("invalid create catalog item accepted: %s", raw)
		}
	}
}

func TestDecodeUpdateCatalogItem(t *testing.T) {
	valid := `{"title":"خبز أبيض","unit":"ربطة","priceMinor":500,"currency":"YER","stockQty":0,"available":false,"revision":"2"}`
	got, rev, ok := decodeUpdateCatalogItem(strings.NewReader(valid))
	if !ok || rev != 2 || got.StockQty != 0 || got.Available || got.Revision != "2" {
		t.Fatalf("valid update catalog item rejected: (%+v, %d, %v)", got, rev, ok)
	}

	for _, raw := range []string{
		strings.Replace(valid, `"revision":"2"`, `"revision":"02"`, 1),
		strings.Replace(valid, `"revision":"2"`, `"revision":"0"`, 1),
		strings.Replace(valid, `"revision":"2"`, `"revision":2`, 1),
		strings.Replace(valid, `"priceMinor":500`, `"priceMinor":0`, 1),
		strings.Replace(valid, `"stockQty":0`, `"stockQty":-1`, 1),
	} {
		if _, _, ok := decodeUpdateCatalogItem(strings.NewReader(raw)); ok {
			t.Errorf("invalid update catalog item accepted: %s", raw)
		}
	}
}

func TestCatalogBoundaryGuards(t *testing.T) {
	a := api{identityURL: "http://127.0.0.1:1", client: &http.Client{}}

	w := httptest.NewRecorder()
	a.ListPublicStoreItems(w, httptest.NewRequest(http.MethodGet, "/public/stores/0/items", nil), 0)
	assertRejection(t, w, http.StatusBadRequest, httpapi.InvalidInput)

	w = httptest.NewRecorder()
	a.ListStoreItems(w, httptest.NewRequest(http.MethodGet, "/stores/1/items", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.CreateStoreItem(w, httptest.NewRequest(http.MethodPost, "/stores/1/items", nil), 1, httpapi.CreateStoreItemParams{})
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.UpdateStoreItem(w, httptest.NewRequest(http.MethodPut, "/stores/1/items/1", nil), 1, 1, httpapi.UpdateStoreItemParams{})
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
}
