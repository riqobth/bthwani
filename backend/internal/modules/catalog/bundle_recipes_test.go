package catalog

import (
	"strings"
	"testing"
)

func TestRecipeInput(t *testing.T) {
	const id = "11111111-1111-4111-8111-111111111111"
	for _, raw := range []string{
		`{"requestId":"` + id + `","name":"x","components":[{"itemId":1,"quantity":1,"quantity":2}]}`,
		`{"requestId":"` + id + `","name":"x","name":"y","components":[{"itemId":1,"quantity":1}]}`,
		`{"requestId":"` + id + `","name":" x","components":[{"itemId":1,"quantity":1}]}`,
		`{"requestId":"` + id + `","name":"x","components":[]}`,
		`{"requestId":"bad","name":"x","components":[{"itemId":1,"quantity":1}]}`,
		`{"requestId":"` + id + `","name":"x","components":[{"itemId":1,"quantity":1}]} null`,
	} {
		if _, _, _, _, ok := recipeInput(strings.NewReader(raw)); ok {
			t.Errorf("accepted %s", raw)
		}
	}
	request, name, items, units, ok := recipeInput(strings.NewReader(`{"requestId":"` + id + `","name":"حزمة","components":[{"itemId":2,"quantity":3}]}`))
	if !ok || request.String() != id || name != "حزمة" || len(items) != 1 || items[0] != 2 || units[0] != 3 {
		t.Fatal(request, name, items, units, ok)
	}
}
