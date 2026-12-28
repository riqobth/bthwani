package internal_test

import (
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

// UUIDs received over product HTTP contracts use the shared wire parsers.
// Identity's external provider responses retain their provider-specific parsing.
func TestModuleUUIDParsingUsesWireBoundary(t *testing.T) {
	providerFiles := map[string]bool{"identity/scoped_sessions.go": true, "identity/session.go": true}
	root := "modules"
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
			return err
		}
		rel, err := filepath.Rel(root, path)
		if err != nil || providerFiles[filepath.ToSlash(rel)] {
			return err
		}
		file, err := parser.ParseFile(token.NewFileSet(), path, nil, 0)
		if err != nil {
			return err
		}
		for _, imp := range file.Imports {
			name, err := strconv.Unquote(imp.Path.Value)
			if err != nil || name != "github.com/google/uuid" {
				continue
			}
			alias := "uuid"
			if imp.Name != nil {
				alias = imp.Name.Name
			}
			if alias == "." {
				t.Errorf("%s uses a dot import for UUID parsing", path)
				continue
			}
			ast.Inspect(file, func(node ast.Node) bool {
				call, ok := node.(*ast.CallExpr)
				if !ok {
					return true
				}
				selector, ok := call.Fun.(*ast.SelectorExpr)
				if !ok || selector.Sel.Name != "Parse" {
					return true
				}
				if ident, ok := selector.X.(*ast.Ident); ok && ident.Name == alias {
					t.Errorf("%s parses a UUID directly; use the HTTP wire parser", path)
				}
				return true
			})
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}

const modulePrefix = "github.com/riqobth/bthwani/backend/internal/modules/"

// allowedCrossModuleImports defines the explicit domain-to-domain import allowlist.
// Cross-module imports outside this map require architectural review.
var allowedCrossModuleImports = map[string]map[string]bool{
	"catalog": {
		"inventory": true,
	},
}

func TestBackendModuleBoundaries(t *testing.T) {
	fset := token.NewFileSet()
	modulesRoot := filepath.Join("modules")

	err := filepath.WalkDir(modulesRoot, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.HasSuffix(path, ".go") {
			return err
		}
		rel, err := filepath.Rel(modulesRoot, path)
		if err != nil {
			return err
		}
		srcModule := strings.Split(filepath.ToSlash(rel), "/")[0]

		file, err := parser.ParseFile(fset, path, nil, parser.ImportsOnly)
		if err != nil {
			t.Errorf("parse %s: %v", path, err)
			return nil
		}
		for _, imp := range file.Imports {
			importPath := strings.Trim(imp.Path.Value, `"`)
			if !strings.HasPrefix(importPath, modulePrefix) {
				continue
			}
			rest := strings.TrimPrefix(importPath, modulePrefix)
			parts := strings.Split(rest, "/")
			targetModule := parts[0]
			if targetModule == srcModule {
				continue
			}
			if len(parts) > 1 && parts[1] == "internal" {
				t.Errorf("%s imports private package %s of module %s", path, importPath, targetModule)
				continue
			}
			if !allowedCrossModuleImports[srcModule][targetModule] {
				t.Errorf("%s imports disallowed module %s (%s)", path, targetModule, importPath)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatalf("walk modules: %v", err)
	}
}

// The executable delegates composition to bootstrap rather than importing
// domain, storage or transport implementations itself.
func TestCmdAPIImportsOnlyBootstrap(t *testing.T) {
	const project = "github.com/riqobth/bthwani/backend/"
	entries, err := filepath.Glob(filepath.Join("..", "cmd", "api", "*.go"))
	if err != nil {
		t.Fatal(err)
	}
	for _, entry := range entries {
		if strings.HasSuffix(entry, "_test.go") {
			continue
		}
		file, err := parser.ParseFile(token.NewFileSet(), entry, nil, parser.ImportsOnly)
		if err != nil {
			t.Fatal(err)
		}
		for _, imp := range file.Imports {
			path, err := strconv.Unquote(imp.Path.Value)
			if err != nil {
				t.Fatal(err)
			}
			if strings.HasPrefix(path, project) && path != project+"internal/bootstrap" {
				t.Errorf("%s imports %s; compose the server in bootstrap", entry, path)
			}
		}
	}
}

func TestQueriesPackagesPureSqlc(t *testing.T) {
	matches, err := filepath.Glob(filepath.Join("modules", "*", "internal", "queries", "*.go"))
	if err != nil {
		t.Fatalf("glob queries packages: %v", err)
	}
	for _, match := range matches {
		name := filepath.Base(match)
		if name == "db.go" || name == "models.go" || strings.HasSuffix(name, ".sql.go") {
			continue
		}
		t.Errorf("hand-written Go file inside sqlc-generated queries package: %s (move to owning module root)", match)
	}
}

func TestHTTPHandlersNoDirectDB(t *testing.T) {
	fset := token.NewFileSet()
	modulesRoot := filepath.Join("modules")

	err := filepath.WalkDir(modulesRoot, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
			return err
		}
		name := filepath.Base(path)
		if name != "http.go" && !strings.HasSuffix(name, "_http.go") {
			return nil
		}
		file, err := parser.ParseFile(fset, path, nil, parser.ImportsOnly)
		if err != nil {
			t.Errorf("parse %s: %v", path, err)
			return nil
		}
		for _, imp := range file.Imports {
			if strings.Trim(imp.Path.Value, `"`) == "github.com/jackc/pgx/v5/pgxpool" {
				t.Errorf("%s imports pgxpool directly; route database access through the module store", path)
			}
		}
		src, err := os.ReadFile(path)
		if err != nil {
			t.Errorf("read %s: %v", path, err)
			return nil
		}
		text := string(src)
		for _, needle := range []string{".db.Query(", ".db.QueryRow(", ".db.Exec("} {
			if strings.Contains(text, needle) {
				t.Errorf("%s calls %s directly; route database access through the module store", path, needle)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatalf("walk modules: %v", err)
	}
}

func TestModulesUseSqlcNoRawDB(t *testing.T) {
	modulesRoot := filepath.Join("modules")
	rawDBNeedles := []string{".db.Query(", ".db.QueryRow(", ".db.Exec(", ".tx.Query(", ".tx.QueryRow(", ".tx.Exec(", "QueryGroupJSON"}
	rawSQLNeedles := []string{`"SELECT `, "`SELECT "}

	err := filepath.WalkDir(modulesRoot, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
			return err
		}
		slash := filepath.ToSlash(path)
		if strings.Contains(slash, "/internal/queries/") {
			return nil
		}
		src, err := os.ReadFile(path)
		if err != nil {
			t.Errorf("read %s: %v", path, err)
			return nil
		}
		text := string(src)
		for _, needle := range rawDBNeedles {
			if strings.Contains(text, needle) {
				t.Errorf("%s contains %s; route module database access through sqlc queries", path, needle)
			}
		}
		name := filepath.Base(path)
		if name == "http.go" || strings.HasSuffix(name, "_http.go") || name == "groups_module.go" {
			for _, needle := range rawSQLNeedles {
				if strings.Contains(text, needle) {
					t.Errorf("%s embeds raw SQL (%s); move query into module sqlc queries", path, needle)
				}
			}
		}
		return nil
	})
	if err != nil {
		t.Fatalf("walk modules: %v", err)
	}
}
