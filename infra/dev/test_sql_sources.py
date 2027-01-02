from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from sql_sources import check_sqlc_version, check_definition_ownership, check_function_privileges, check_query_ownership, check_schema, check_schema_state, check_trigger_ownership, check_write_ownership, refresh_schema_manifest


class SqlcVersionTests(unittest.TestCase):
    def test_rejects_unqualified_generator(self):
        with tempfile.TemporaryDirectory(prefix="bthwani-sqlc-version-") as temporary:
            base = Path(temporary)
            (base / "sqlc-version").write_text("1.31.1\n")
            with patch("sql_sources.subprocess.check_output", return_value="v1.31.1\n"):
                check_sqlc_version(base, "sqlc")
            with patch("sql_sources.subprocess.check_output", return_value="v1.32.0\n"):
                with self.assertRaisesRegex(SystemExit, "does not match project version"):
                    check_sqlc_version(base, "sqlc")


class MigrationManifestTests(unittest.TestCase):
    def test_definitions_follow_the_owning_migration(self):
        with tempfile.TemporaryDirectory(prefix="bthwani-definition-ownership-") as temporary:
            path = Path(temporary)
            (path / "00001_catalog_products.sql").write_text("CREATE TABLE catalog.products (id bigint);")
            (path / "00002_constraints_inventory.sql").write_text(
                "ALTER TABLE inventory.stock ADD CONSTRAINT example CHECK (id > 0);\n"
                "CREATE INDEX example ON inventory.stock (id);"
            )
            (path / "00003_foreign_keys_catalog.sql").write_text(
                "ALTER TABLE catalog.variants ADD CONSTRAINT example FOREIGN KEY (id) REFERENCES inventory.stock(id);"
            )
            check_definition_ownership(path)
            wrong = path / "00004_catalog_misplaced.sql"
            for statement in (
                "CREATE TABLE inventory.stock (id bigint);",
                "CREATE FUNCTION finance.calculate() RETURNS void AS $$ SELECT 1 $$ LANGUAGE sql;",
                "CREATE INDEX example ON inventory.stock (id);",
                "ALTER TABLE inventory.stock ADD CONSTRAINT example CHECK (id > 0);",
            ):
                with self.subTest(statement=statement):
                    wrong.write_text(statement)
                    with self.assertRaises(ValueError):
                        check_definition_ownership(path)

    def test_query_writes_follow_the_domain_owner(self):
        with tempfile.TemporaryDirectory(prefix="bthwani-query-ownership-") as temporary:
            queries = Path(temporary) / "internal/modules/inventory/internal/queries"
            queries.mkdir(parents=True)
            query = queries / "query.sql"
            query.write_text("-- name: UpdateStock :exec\nUPDATE inventory.stock SET quantity = 1;")
            check_query_ownership(temporary)
            for statement in (
                "UPDATE commerce.orders SET total = 1;",
                "INSERT INTO finance.entries VALUES (1);",
                "DELETE FROM stock;",
                "EXECUTE 'DELETE FROM inventory.stock';",
            ):
                with self.subTest(statement=statement):
                    query.write_text(statement)
                    with self.assertRaises(ValueError):
                        check_query_ownership(temporary)

    def test_trigger_migration_follows_the_table_owner(self):
        with tempfile.TemporaryDirectory(prefix="bthwani-trigger-ownership-") as temporary:
            path = Path(temporary)
            statement = "CREATE TRIGGER guard BEFORE UPDATE ON inventory.stock FOR EACH ROW EXECUTE FUNCTION inventory.guard();"
            (path / "00001_triggers_inventory.sql").write_text(statement)
            check_trigger_ownership(path)
            (path / "00002_triggers_commerce.sql").write_text(statement)
            with self.assertRaises(ValueError):
                check_trigger_ownership(path)

    def test_function_writes_stay_in_the_owning_schema(self):
        with tempfile.TemporaryDirectory(prefix="bthwani-write-ownership-") as temporary:
            migration = Path(temporary) / "00001_test.sql"
            def source(body):
                return f"-- +goose StatementBegin\nCREATE FUNCTION catalog.change() RETURNS void " \
                    f"LANGUAGE plpgsql AS $$ BEGIN {body} END; $$;\n-- +goose StatementEnd\n"
            migration.write_text(source("UPDATE catalog.products p SET title='UPDATE inventory.stock SET';"))
            check_write_ownership(temporary)
            for body in (
                "UPDATE inventory.stock s SET quantity=1;",
                "INSERT INTO finance.entries VALUES (1);",
                "DELETE FROM products;",
                "EXECUTE 'UPDATE inventory.stock SET quantity=1';",
                "TRUNCATE catalog.products;",
            ):
                with self.subTest(body=body):
                    migration.write_text(source(body))
                    with self.assertRaises(ValueError):
                        check_write_ownership(temporary)

    def test_function_privileges_follow_the_matching_definition(self):
        definition = """-- +goose StatementBegin
CREATE FUNCTION finance.read_value(subject uuid, include_all boolean DEFAULT false) RETURNS boolean
    LANGUAGE sql AS $$ SELECT include_all $$;
-- +goose StatementEnd
"""
        revoke = "REVOKE ALL ON FUNCTION finance.read_value(subject uuid, include_all boolean) FROM PUBLIC;\n"
        grant = "GRANT ALL ON FUNCTION finance.read_value(subject uuid, include_all boolean) TO scope_runtime;\n"
        with tempfile.TemporaryDirectory(prefix="bthwani-function-privileges-") as temporary:
            migration = Path(temporary) / "00001_test.sql"
            migration.write_text(definition + revoke + grant)
            check_function_privileges(temporary)
            migration.write_text(definition.replace("CREATE FUNCTION", "CREATE OR REPLACE FUNCTION") + revoke + grant)
            check_function_privileges(temporary)
            for invalid in (
                definition + "\n" + revoke + grant,
                definition + revoke.replace("include_all boolean", "include_all text") + grant,
                definition + revoke + grant.replace("subject uuid", "subject bigint"),
                definition + revoke + grant + revoke,
            ):
                with self.subTest(source=invalid):
                    migration.write_text(invalid)
                    with self.assertRaises(ValueError):
                        check_function_privileges(temporary)

    def test_manifest_tracks_pending_and_changed_history(self):
        with tempfile.TemporaryDirectory(prefix="bthwani-migration-manifest-") as temporary:
            base = Path(temporary)
            migrations = base / "database/migrations"
            migrations.mkdir(parents=True)
            first = migrations / "00001_initial.sql"
            first.write_text("-- +goose Up\nSELECT 1;\n")
            manifest = base / "database/migrations.sha256"
            applied = base / "applied"

            self.assertTrue(refresh_schema_manifest(base, manifest))
            self.assertFalse(refresh_schema_manifest(base, manifest))
            applied.write_bytes(check_schema(base, manifest))
            self.assertEqual(check_schema_state(base, manifest, applied)[0], "ok")

            (migrations / "00002_next.sql").write_text("-- +goose Up\nSELECT 2;\n")
            self.assertEqual(check_schema_state(base, manifest, applied)[0], "invalid")
            refresh_schema_manifest(base, manifest)
            self.assertEqual(check_schema_state(base, manifest, applied)[0], "pending")

            first.write_text("-- +goose Up\nSELECT 3;\n")
            self.assertEqual(check_schema_state(base, manifest, applied)[0], "invalid")
            refresh_schema_manifest(base, manifest)
            self.assertEqual(check_schema_state(base, manifest, applied)[0], "corrupted")


if __name__ == "__main__":
    unittest.main()
