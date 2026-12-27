from pathlib import Path
import tempfile
import unittest

from sql_sources import check_schema, check_schema_state, refresh_schema_manifest


class MigrationManifestTests(unittest.TestCase):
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
