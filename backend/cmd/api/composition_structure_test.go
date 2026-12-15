package main

import (
	"go/ast"
	"go/parser"
	"go/token"
	"os"
	"reflect"
	"strings"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// The executable composes domain methods; it must not become their implementation owner.
func TestCompositionDoesNotImplementDomainHTTPMethods(t *testing.T) {
	methods := map[string]bool{}
	contract := reflect.TypeFor[httpapi.ServerInterface]()
	for i := 0; i < contract.NumMethod(); i++ {
		methods[contract.Method(i).Name] = true
	}
	files, err := os.ReadDir(".")
	if err != nil {
		t.Fatal(err)
	}
	for _, f := range files {
		if f.IsDir() || !strings.HasSuffix(f.Name(), ".go") || strings.HasSuffix(f.Name(), "_test.go") {
			continue
		}
		tree, err := parser.ParseFile(token.NewFileSet(), f.Name(), nil, 0)
		if err != nil {
			t.Fatal(err)
		}
		for _, decl := range tree.Decls {
			if fn, ok := decl.(*ast.FuncDecl); ok && fn.Recv != nil && methods[fn.Name.Name] {
				t.Errorf("%s: domain HTTP method %s belongs at its domain owner", f.Name(), fn.Name.Name)
			}
		}
	}
}
