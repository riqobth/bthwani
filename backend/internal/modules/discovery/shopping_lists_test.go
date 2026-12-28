package discovery

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestShoppingListResponseValidation(t *testing.T) {
	const good = `{"revision":"3","lists":[{"id":"00000000-0000-4000-8000-000000000001","name":"قائمة","items":[{"storeId":2,"itemId":3,"quantity":1}]}]}`
	if _, ok := decodeShoppingLists([]byte(good)); !ok {
		t.Fatal("valid response rejected")
	}
	for _, replacement := range [][2]string{
		{`"3"`, `"03"`},
		{`"3"`, `"9007199254740992"`},
		{`"name":"قائمة"`, `"name":" قائمة"`},
		{`"name":"قائمة"`, `"name":""`},
		{`"quantity":1`, `"quantity":0`},
		{`"quantity":1`, `"quantity":10001`},
		{`"itemId":3`, `"itemId":9007199254740992`},
		{`"quantity":1`, `"quantity":1,"price":10`},
	} {
		raw := strings.Replace(good, replacement[0], replacement[1], 1)
		if _, ok := decodeShoppingLists([]byte(raw)); ok {
			t.Errorf("invalid response accepted: %s", raw)
		}
	}
	var value map[string]any
	if err := json.Unmarshal([]byte(good), &value); err != nil {
		t.Fatal(err)
	}
	lists := value["lists"].([]any)
	value["lists"] = append(lists, lists[0])
	raw, err := json.Marshal(value)
	if err != nil {
		t.Fatal(err)
	}
	if _, ok := decodeShoppingLists(raw); ok {
		t.Fatal("duplicate list identity accepted")
	}
}

func TestListRevisionIsCanonicalAndSafe(t *testing.T) {
	for _, s := range []string{"", "-1", "01", "9007199254740992", "1e2"} {
		if _, ok := listRevision(s); ok {
			t.Errorf("invalid revision %q accepted", s)
		}
	}
	for _, s := range []string{"0", "1", "9007199254740991"} {
		if _, ok := listRevision(s); !ok {
			t.Errorf("valid revision %q rejected", s)
		}
	}
}
