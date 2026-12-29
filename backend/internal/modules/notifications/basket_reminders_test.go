package notifications

import (
	"encoding/json"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestBasketRequest(t *testing.T) {
	key := "00000000-0000-4000-8000-000000000001"
	valid := `{"requestId":"` + key + `","consent":true,"items":[{"storeId":2,"itemId":7,"quantity":3},{"storeId":1,"itemId":9,"quantity":1}]}`
	request := func(body string, consent bool) (bool, []basketReminderItem) {
		r := httptest.NewRequest("POST", "/me/basket-reminder", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		_, items, ok := basketRequest(r, consent)
		return ok, items
	}
	ok, items := request(valid, true)
	if !ok || len(items) != 2 || items[0] != (basketReminderItem{StoreID: 1, ItemID: 9, Quantity: 1}) || items[1].StoreID != 2 {
		t.Fatalf("invalid canonical items: %v %v", ok, items)
	}
	for _, body := range []string{
		strings.Replace(valid, `"consent":true`, `"consent":false`, 1),
		strings.Replace(valid, key, "00000000-0000-0000-0000-000000000000", 1),
		strings.Replace(valid, `"consent":true`, `"consent":true,"consent":true`, 1),
		strings.Replace(valid, `"quantity":3`, `"quantity":3,"quantity":3`, 1),
		strings.Replace(valid, `"quantity":3`, `"quantity":3,"price":5`, 1),
		strings.Replace(valid, `"quantity":3`, `"quantity":1.0`, 1),
		strings.Replace(valid, `"quantity":3`, `"quantity":10001`, 1),
		strings.Replace(valid, `"storeId":2`, `"storeId":9007199254740992`, 1),
		strings.Replace(valid, `"storeId":1,"itemId":9`, `"storeId":2,"itemId":7`, 1),
		strings.Replace(valid, `"items":[`, `"items":[null,`, 1),
		valid + "{}",
		strings.Repeat(" ", 65537) + valid,
	} {
		if ok, _ := request(body, true); ok {
			t.Errorf("accepted invalid body %s", body[:min(len(body), 150)])
		}
	}
	if ok, _ := request(valid, false); ok {
		t.Fatal("accepted consent fields in reconcile")
	}
	if ok, _ := request(`{"items":[{"storeId":1,"itemId":2,"quantity":1}]}`, false); !ok {
		t.Fatal("rejected valid reconciliation")
	}
}

func TestBasketReminderResultValidation(t *testing.T) {
	valid := `{"id":1,"requestId":"00000000-0000-4000-8000-000000000001","items":[{"storeId":1,"itemId":2,"quantity":1}],"state":"pending","createdAt":"2026-12-29T00:00:00Z","dueAt":"2026-12-30T00:00:00Z","deliveredAt":null,"read":false}`
	if _, ok := decodeBasketReminder([]byte(valid)); !ok {
		t.Fatal("rejected valid pending reminder")
	}
	delivered := strings.Replace(valid, `"state":"pending"`, `"state":"delivered"`, 1)
	delivered = strings.Replace(delivered, `"deliveredAt":null`, `"deliveredAt":"2026-12-30T00:00:01Z"`, 1)
	if _, ok := decodeBasketReminder([]byte(delivered)); !ok {
		t.Fatal("rejected delivered reminder")
	}
	if !uniqueBasketJSON([]byte(`{"items":[` + delivered + `],"more":false}`)) {
		t.Fatal("rejected valid nested reminder history")
	}
	if uniqueBasketJSON([]byte(`{"items":[{"items":[{"quantity":1,"quantity":2}]}],"more":false}`)) {
		t.Fatal("accepted duplicate key in history")
	}
	for _, raw := range []string{
		strings.Replace(valid, `,"read":false`, "", 1),
		strings.Replace(valid, `,"deliveredAt":null`, "", 1),
		strings.Replace(valid, `"read":false`, `"read":true`, 1),
		strings.Replace(valid, `"state":"pending"`, `"state":"delivered"`, 1),
		strings.Replace(valid, `"dueAt":"2026-12-30T00:00:00Z"`, `"dueAt":"2026-12-28T00:00:00Z"`, 1),
		strings.Replace(valid, `"quantity":1`, `"quantity":0`, 1),
		strings.Replace(valid, `"id":1`, `"id":1,"id":2`, 1),
	} {
		if json.Valid([]byte(raw)) {
			if _, ok := decodeBasketReminder([]byte(raw)); ok {
				t.Errorf("accepted invalid result %s", raw)
			}
		}
	}
}
