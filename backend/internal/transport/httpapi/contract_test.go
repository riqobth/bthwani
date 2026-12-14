package httpapi

import (
	"encoding/json"
	"io/fs"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

const contractRoot = "../../../contracts/http"

func TestOpenAPISourcesUseJSON(t *testing.T) {
	err := filepath.WalkDir(contractRoot, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() {
			return err
		}
		switch strings.ToLower(filepath.Ext(path)) {
		case ".yaml", ".yml":
			t.Errorf("use JSON for OpenAPI sources: %s", path)
		case ".json":
			data, err := os.ReadFile(path)
			if err != nil {
				return err
			}
			if !json.Valid(data) {
				t.Errorf("invalid JSON: %s", path)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}

func TestGeneratedSpecMatchesCanonicalContract(t *testing.T) {
	source, err := os.ReadFile(contractRoot + "/openapi.json")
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
