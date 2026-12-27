from pathlib import Path
import hashlib
import tempfile
import unittest
from unittest.mock import patch
import stat

from build import refresh_schema_manifest, schema_status, publish_generated


class SchemaStatusTests(unittest.TestCase):
    def test_refresh_rejects_empty_migration_stream_without_changing_manifest(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "database/migrations").mkdir(parents=True)
            manifest = root / "manifest"
            manifest.write_text("existing")
            with self.assertRaisesRegex(SystemExit, "No local SQL migrations"):
                refresh_schema_manifest(root, manifest)
            self.assertEqual(manifest.read_text(), "existing")

    def test_refresh_tracks_added_changed_and_removed_local_migrations(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            folder = root / "database/migrations"
            folder.mkdir(parents=True)
            first = folder / "00001_first.sql"
            first.write_text("SELECT 1;")
            manifest = root / "manifest"
            self.assertTrue(refresh_schema_manifest(root, manifest))
            inode = manifest.stat().st_ino
            self.assertFalse(refresh_schema_manifest(root, manifest))
            self.assertEqual(manifest.stat().st_ino, inode)
            first.write_text("SELECT 2;")
            second = folder / "00002_second.sql"
            second.write_text("SELECT 3;")
            self.assertTrue(refresh_schema_manifest(root, manifest))
            self.assertIn(hashlib.sha256(first.read_bytes()).hexdigest(), manifest.read_text())
            self.assertIn("database/migrations/00002_second.sql", manifest.read_text())
            first.unlink()
            self.assertTrue(refresh_schema_manifest(root, manifest))
            self.assertNotIn("00001_first.sql", manifest.read_text())
            self.assertIn("matches", schema_status(root, manifest, manifest))

    def test_inventory_diagnostic_names_added_and_missing_migrations(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            folder = root / "database/migrations"
            folder.mkdir(parents=True)
            extra = folder / "00002_unlisted.sql"
            extra.write_text("SELECT 2;")
            manifest = root / "manifest"
            manifest.write_text("0" * 64 + "  database/migrations/00001_missing.sql\n")
            result = schema_status(root, manifest, root / "applied")
            self.assertIn("Unlisted: database/migrations/00002_unlisted.sql", result)
            self.assertIn("Missing: database/migrations/00001_missing.sql", result)

    def test_reports_pending_current_and_divergent_without_mutation(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            folder=root/'database/migrations'
            folder.mkdir(parents=True)
            first=folder/'00001_first.sql'
            first.write_text('SELECT 1;')
            manifest=root/'manifest'
            applied=root/'applied'
            def entry(path):
                return hashlib.sha256(path.read_bytes()).hexdigest()+'  '+str(path.relative_to(root))+'\n'
            manifest.write_text(entry(first))
            self.assertIn('not recorded',schema_status(root,manifest,applied))
            applied.write_bytes(manifest.read_bytes())
            self.assertIn('matches',schema_status(root,manifest,applied))
            second=folder/'00002_second.sql'
            second.write_text('SELECT 2;')
            manifest.write_text(entry(first)+entry(second))
            self.assertIn('activation pending',schema_status(root,manifest,applied))
            first.write_text('SELECT 3;')
            self.assertIn('validation blocked',schema_status(root,manifest,applied))
            manifest.write_text(entry(first)+entry(second))
            self.assertIn('history differs',schema_status(root,manifest,applied))
            self.assertEqual(len(applied.read_text().splitlines()),1)

class GeneratedSourceTests(unittest.TestCase):
    def test_changed_source_is_private_and_unchanged_source_is_preserved(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            src, dst = root / "staged.go", root / "generated.go"
            src.write_bytes(b"generated source")
            publish_generated(src, dst)
            self.assertEqual(dst.read_bytes(), src.read_bytes())
            self.assertEqual(stat.S_IMODE(dst.stat().st_mode), 0o600)
            inode = dst.stat().st_ino
            publish_generated(src, dst)
            self.assertEqual(dst.stat().st_ino, inode)
            src.write_bytes(b"updated source")
            publish_generated(src, dst)
            self.assertEqual(dst.read_bytes(), src.read_bytes())
            self.assertEqual(stat.S_IMODE(dst.stat().st_mode), 0o600)
            self.assertEqual(set(root.iterdir()), {src, dst})

    def test_failed_replace_preserves_previous_source_and_cleans_temporary_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            src, dst = root / "staged.go", root / "generated.go"
            src.write_bytes(b"new")
            dst.write_bytes(b"original")
            with patch("build.os.replace", side_effect=OSError("replacement failed")):
                with self.assertRaisesRegex(OSError, "replacement failed"):
                    publish_generated(src, dst)
            self.assertEqual(dst.read_bytes(), b"original")
            self.assertEqual(set(root.iterdir()), {src, dst})
