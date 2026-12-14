package httpapi

import (
	"encoding/json"
	"os"
	"reflect"
	"testing"
)

func TestGeneratedSpecMatchesCanonicalContract(t *testing.T) {
	source, err := os.ReadFile("../../../contracts/http/openapi.json")
	if err != nil {
		t.Fatal(err)
	}
	embedded, err := GetSpecJSON()
	if err != nil {
		t.Fatal(err)
	}
	var want, got any
	if err = json.Unmarshal(source, &want); err != nil {
		t.Fatal(err)
	}
	if err = json.Unmarshal(embedded, &got); err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(want, got) {
		t.Fatal("regenerate HTTP bindings from the canonical contract")
	}
}
