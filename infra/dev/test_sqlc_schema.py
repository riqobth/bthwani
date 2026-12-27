"""sqlc staging copies the canonical schema and queries into an isolated dir."""
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from sqlc_schema import generate_staged_sqlc, prepare_sqlc_schema, stage_sqlc_inputs


class SqlcSchemaTests(unittest.TestCase):
    def test_prepare_sqlc_schema_is_a_noop_for_rebuilt_stream(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            migration = root / "database/migrations/00001_schema_pre_data.sql"
            migration.parent.mkdir(parents=True)
            source = "-- +goose Up\nCREATE SCHEMA example;\n"
            migration.write_text(source)
            prepare_sqlc_schema(root)
            self.assertEqual(migration.read_text(), source)

    def test_live_and_clean_generation_use_an_isolated_complete_schema(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            backend, stage = root / "backend", root / "stage"
            stage.mkdir()
            migration = backend / "database/migrations/00001_schema_pre_data.sql"
            migration.parent.mkdir(parents=True)
            original = "-- +goose Up\nCREATE SCHEMA example;\n"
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
                self.assertEqual((stage / migration.relative_to(backend)).read_text(), original)
                self.assertEqual((stage / extra.relative_to(backend)).read_text(), extra.read_text())
                self.assertEqual((stage / "sqlc.yaml").read_text(), config.read_text())
                raise RuntimeError("generator failed")

            with patch("sqlc_schema.subprocess.run", side_effect=check_generation):
                with self.assertRaisesRegex(RuntimeError, "generator failed"):
                    generate_staged_sqlc(stage, "fixture-sqlc")
            self.assertEqual(migration.read_text(), original)
