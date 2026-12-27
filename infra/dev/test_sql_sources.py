from pathlib import Path
import tempfile
import unittest

from sql_sources import check_function_privileges, check_schema, check_schema_state, refresh_schema_manifest


class MigrationManifestTests(unittest.TestCase):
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
