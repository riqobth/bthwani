package internal_test

import (
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const modulePrefix = "github.com/riqobth/bthwani/backend/internal/modules/"

// allowedCrossModuleImports defines the explicit domain-to-domain import allowlist.
// Cross-module imports outside this map require architectural review.
var allowedCrossModuleImports = map[string]map[string]bool{
	"commerce": {
		"catalog": true,
	},
}

// allowedCmdAPIFiles defines the bootstrap-only files permitted in cmd/api.
// Domain simulations and business handlers must live under backend/internal/.
var allowedCmdAPIFiles = map[string]bool{
	"browser_write.go":  true,
	"composition.go":    true,
	"config.go":         true,
	"main.go":           true,
	"product_routes.go": true,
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

func TestCmdAPIBootstrapOnly(t *testing.T) {
	cmdAPIRoot := filepath.Join("..", "cmd", "api")
	entries, err := filepath.Glob(filepath.Join(cmdAPIRoot, "*.go"))
	if err != nil {
		t.Fatalf("glob cmd/api: %v", err)
	}
	for _, entry := range entries {
		name := filepath.Base(entry)
		if strings.HasSuffix(name, "_test.go") {
			continue
		}
		if !allowedCmdAPIFiles[name] {
			t.Errorf("unexpected non-bootstrap file in cmd/api: %s (move domain logic under backend/internal/)", name)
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
