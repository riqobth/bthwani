"""The sqlc compatibility view must never change the canonical migration."""
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from sqlc_schema import generate_staged_sqlc, prepare_sqlc_schema, stage_sqlc_inputs


class SqlcSchemaTests(unittest.TestCase):
    def test_only_staged_rename_declaration_is_normalized(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            original = root / "original.sql"
            source = ("ALTER FUNCTION catalog.valid_offer_import_commands(jsonb) RENAME TO old_name;\n"
                      "CREATE FUNCTION catalog.valid_offer_import_commands(commands jsonb) RETURNS boolean;\n")
            original.write_text(source)
            staged = root / "stage/database/migrations/00224_catalogue_import_updates.sql"
            staged.parent.mkdir(parents=True)
            staged.write_text(source)
            prepare_sqlc_schema(root / "stage")
            self.assertEqual(original.read_text(), source)
            self.assertIn("CREATE OR REPLACE FUNCTION", staged.read_text())
            with self.assertRaises(ValueError):
                prepare_sqlc_schema(root / "stage")

    def test_absent_migration_needs_no_view(self):
        with tempfile.TemporaryDirectory() as temporary:
            prepare_sqlc_schema(temporary)

    def test_live_and_clean_generation_use_an_isolated_complete_schema(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            backend, stage = root / "backend", root / "stage"
            stage.mkdir()
            migration = backend / "database/migrations/00224_catalogue_import_updates.sql"
            migration.parent.mkdir(parents=True)
            original = "CREATE FUNCTION catalog.valid_offer_import_commands(commands jsonb);\n"
            migration.write_text(original)
            config = backend / "sqlc.yaml"
            config.write_text("version: 2\n")
            query = backend / "internal/modules/example/internal/queries/query.sql"
            query.parent.mkdir(parents=True)
            query.write_text("SELECT 1;\n")
            extra = query.with_name("extra.sql")
            extra.write_text("SELECT 2;\n")
            stage_sqlc_inputs(backend, stage, [query, extra])

            def check_generation(command, cwd, check):
                self.assertEqual(command, ["fixture-sqlc", "generate"])
                self.assertEqual(cwd, stage)
                self.assertTrue(check)
                self.assertIn("CREATE OR REPLACE FUNCTION", (stage / migration.relative_to(backend)).read_text())
                self.assertEqual((stage / extra.relative_to(backend)).read_text(), extra.read_text())
                self.assertEqual((stage / "sqlc.yaml").read_text(), config.read_text())
                raise RuntimeError("generator failed")

            with patch("sqlc_schema.subprocess.run", side_effect=check_generation):
                with self.assertRaisesRegex(RuntimeError, "generator failed"):
                    generate_staged_sqlc(stage, "fixture-sqlc")
            self.assertEqual(migration.read_text(), original)

    def test_measured_renames_are_normalized_only_in_staging(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            migration = root / "database/migrations/00287_measured_sale_quantities.sql"
            migration.parent.mkdir(parents=True)
            source = ("ALTER FUNCTION inventory.receive_stock(uuid, bigint)\n RENAME TO receive_stock_legacy;\n"
                      "CREATE FUNCTION inventory.receive_stock(subject uuid, item bigint) RETURNS jsonb;\n")
            migration.write_text(source)
            prepare_sqlc_schema(root)
            self.assertIn("CREATE OR REPLACE FUNCTION inventory.receive_stock", migration.read_text())
            self.assertIn("ALTER FUNCTION inventory.receive_stock", migration.read_text())
            with self.assertRaises(ValueError):
                prepare_sqlc_schema(root)

    def test_missing_measured_wrapper_fails_closed(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            migration = root / "database/migrations/00287_measured_sale_quantities.sql"
            migration.parent.mkdir(parents=True)
            migration.write_text("ALTER FUNCTION inventory.receive_stock(uuid) RENAME TO old;\n")
            with self.assertRaisesRegex(ValueError, "inventory.receive_stock"):
                prepare_sqlc_schema(root)
