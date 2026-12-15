from pathlib import Path
import hashlib
import tempfile
import unittest

from build import schema_status


class SchemaStatusTests(unittest.TestCase):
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
