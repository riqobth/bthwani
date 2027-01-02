package httpapi

import (
	"testing"
)

func TestNullableReferencedPropertiesAcceptNull(t *testing.T) {
	doc, err := GetSwagger()
	if err != nil {
		t.Fatal(err)
	}
	count := 0
	for name, schema := range doc.Components.Schemas {
		for property, value := range schema.Value.Properties {
			if value.Value == nil {
				continue
			}
			if _, ok := value.Value.Extensions["x-go-type"]; !ok || len(value.Value.AnyOf) == 0 {
				continue
			}
			count++
			if err := value.Value.VisitJSON(nil); err != nil {
				t.Errorf("%s.%s rejects null: %v", name, property, err)
			}
		}
	}
	if count == 0 {
		t.Fatal("no nullable references checked")
	}
}
