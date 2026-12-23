"""The sqlc compatibility view must never change the canonical migration."""
from pathlib import Path
import tempfile
import unittest

from sqlc_schema import prepare_sqlc_schema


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
