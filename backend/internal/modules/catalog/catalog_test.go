package catalog

import (
	"strings"
	"testing"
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
		strings.Replace(valid, `"priceMinor":250`, `"priceMinor":-1`, 1),
		strings.Replace(valid, `"priceMinor":250,`, "", 1),
		strings.Replace(valid, `"priceMinor":250`, `"priceMinor":null`, 1),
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
		strings.Replace(valid, `"priceMinor":500`, `"priceMinor":-1`, 1),
		strings.Replace(valid, `"stockQty":0`, `"stockQty":-1`, 1),
	} {
		if _, _, ok := decodeUpdateCatalogItem(strings.NewReader(raw)); ok {
			t.Errorf("invalid update catalog item accepted: %s", raw)
		}
	}
}

func TestExplicitZeroOfferPrice(t *testing.T) {
	create := `{"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed","title":"Free","unit":"piece","priceMinor":0,"currency":"YER","stockQty":1,"available":true}`
	if got, ok := decodeCreateCatalogItem(strings.NewReader(create)); !ok || got.PriceMinor != 0 {
		t.Fatal("explicit zero create rejected")
	}
	update := `{"title":"Free","unit":"piece","priceMinor":0,"currency":"YER","stockQty":1,"available":true,"revision":"1"}`
	if got, _, ok := decodeUpdateCatalogItem(strings.NewReader(update)); !ok || got.PriceMinor != 0 {
		t.Fatal("explicit zero update rejected")
	}
	shared := `{"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed","sourceRevision":"1","priceMinor":0,"currency":"YER","available":true}`
	if got, _, ok := decodeSharedOffer(strings.NewReader(shared)); !ok || got.PriceMinor != 0 {
		t.Fatal("explicit zero shared offer rejected")
	}
	for _, raw := range []string{strings.Replace(shared, `"priceMinor":0,`, "", 1), strings.Replace(shared, `"priceMinor":0`, `"priceMinor":null`, 1), strings.Replace(shared, `"priceMinor":0`, `"priceMinor":-1`, 1)} {
		if _, _, ok := decodeSharedOffer(strings.NewReader(raw)); ok {
			t.Fatal("missing or invalid shared price accepted")
		}
	}
}
